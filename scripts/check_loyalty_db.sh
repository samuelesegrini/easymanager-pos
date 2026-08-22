#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert f "authenticated non scrive movimenti punti a mano" \
  "select has_table_privilege('authenticated','loyalty_movements','insert')"
assert t "payments.customer_id ha la FK sui clienti" \
  "select count(*)=1 from pg_constraint where conname='payments_customer_fk'"

assert_sql_succeeds "i punti maturano sull'incasso e il riscatto li scala" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_cust uuid; v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_total bigint; v_sub uuid := gen_random_uuid();
  v_points int; v_sconto int; v_prima int;
begin
  select id into v_cust from customers where card_code='TESSERA-DEV-1';
  if v_cust is null then raise exception 'seed: manca il cliente di sviluppo'; end if;
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents*quantity) into v_total from order_lines where order_id=v_order;

  -- Si misura la VARIAZIONE, non il saldo assoluto: il cliente di sviluppo accumula
  -- punti anche dai test di integrazione, e un assert sul totale sarebbe una
  -- scommessa su quanti run sono passati prima.
  select punti into v_prima from customer_points where customer_id=v_cust;

  -- Incasso col cliente: i punti devono maturare da soli (trigger).
  perform record_payment(v_order,'contanti',v_total::int,null,null,v_staff,v_cust);
  select punti into v_points from customer_points where customer_id=v_cust;
  if (v_points - v_prima) <> (v_total / 100)::int then
    raise exception 'punti maturati errati: % (atteso %)',
      (v_points - v_prima), (v_total/100)::int;
  end if;

  -- Riscatto: torna lo sconto in centesimi e il saldo scende.
  v_sconto := redeem_points(v_cust, 10);
  if v_sconto <> 50 then raise exception 'sconto errato: %', v_sconto; end if;
  if (select punti from customer_points where customer_id=v_cust) <> v_points - 10 then
    raise exception 'saldo non scalato dal riscatto';
  end if;

  -- Non si riscatta più di quanto si ha.
  begin
    perform redeem_points(v_cust, 100000);
    raise exception 'riscatto oltre il saldo accettato';
  exception when check_violation then null;
  end;
end
\$\$;
rollback;"

assert_sql_succeeds "un incasso senza cliente non matura punti" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid;
  v_before int; v_after int; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='4';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',1,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select count(*) into v_before from loyalty_movements;
  perform record_payment(v_order,'contanti',100,null,null,v_staff,null);
  select count(*) into v_after from loyalty_movements;
  if v_after <> v_before then raise exception 'punti maturati senza cliente'; end if;
end
\$\$;
rollback;"

assert_sql_succeeds "la cucina non riscatta punti" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
set local role authenticated;
do \$\$
declare v_cust uuid;
begin
  select id into v_cust from customers where card_code='TESSERA-DEV-1';
  begin
    perform redeem_points(v_cust, 1);
    raise exception 'cucina ha riscattato punti';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

assert_sql_succeeds "il riscatto sul conto e' atomico: o punti e sconto, o niente" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_cust uuid; v_table uuid; v_staff uuid; v_item uuid;
  v_ieri uuid; v_oggi uuid; v_sub uuid;
  v_totale bigint; v_prima int; v_dopo int;
  v_sconto int; v_pagamenti int; v_legati int;
begin
  select id into v_cust from customers where card_code='TESSERA-DEV-1';
  if v_cust is null then raise exception 'seed: manca il cliente di sviluppo'; end if;
  select id into v_table from tables where name='4';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  -- Visita di ieri: si paga tutto col cliente agganciato, e i punti maturano.
  -- Serve un saldo da cui riscattare che non dipenda da quanti run sono passati.
  v_sub := gen_random_uuid();
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',4,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_ieri from order_lines where submission_id=v_sub limit 1;
  select coalesce(sum(unit_price_cents::bigint*quantity),0) into v_totale
    from order_lines where order_id=v_ieri;
  select v_totale + coalesce(covers::bigint*cover_charge_cents,0) into v_totale
    from orders where id=v_ieri;
  perform record_payment(v_ieri,'contanti',v_totale::int,null,null,v_staff,v_cust);

  select punti into v_prima from customer_points where customer_id=v_cust;
  if v_prima < 10 then raise exception 'seed: saldo punti insufficiente (%)', v_prima; end if;

  -- Visita di oggi: il conto resta aperto, e i punti si spendono qui.
  v_sub := gen_random_uuid();
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,
                      'variants','[]'::jsonb,'course',1)));
  select order_id into v_oggi from order_lines where submission_id=v_sub limit 1;

  v_sconto := redeem_points_as_payment(v_cust, v_oggi, 10, v_staff);
  if v_sconto <> 50 then raise exception 'sconto errato: %', v_sconto; end if;

  select count(*) into v_pagamenti from payments
   where order_id=v_oggi and method='altro' and amount_cents=50;
  if v_pagamenti <> 1 then raise exception 'sconto non registrato sul conto'; end if;

  -- Il movimento di riscatto DEVE puntare al pagamento che lo incarna: e' il
  -- legame che rende «punti scalati senza sconto» una riga impossibile, invece
  -- di un'ipotesi da verificare a mano.
  select count(*) into v_legati from loyalty_movements m
    join payments p on p.id = m.payment_id
   where m.customer_id=v_cust and m.reason='riscatto' and p.order_id=v_oggi;
  if v_legati <> 1 then raise exception 'movimento punti non legato al pagamento'; end if;

  -- Da 50 centesimi il trigger non fa maturare nulla (serve 1,00 EUR per punto),
  -- quindi il saldo scende esattamente dei punti riscattati.
  select punti into v_dopo from customer_points where customer_id=v_cust;
  if v_dopo <> v_prima - 10 then
    raise exception 'saldo dopo il riscatto: % (atteso %)', v_dopo, v_prima - 10;
  end if;

  -- E ora il caso che l'audit ha trovato: il riscatto fallisce a meta' strada.
  -- Si chiude il conto pagandolo (record_payment chiude da solo a saldo
  -- raggiunto: niente UPDATE diretta, niente dipendenza dalle policy RLS), poi
  -- si riscatta su un ordine non piu' aperto. Deve fallire PER INTERO.
  select coalesce(sum(unit_price_cents::bigint*quantity),0) into v_totale
    from order_lines where order_id=v_oggi;
  select v_totale + coalesce(covers::bigint*cover_charge_cents,0)
       - coalesce((select sum(amount_cents::bigint) from payments where order_id=v_oggi),0)
    into v_totale from orders where id=v_oggi;
  perform record_payment(v_oggi,'contanti',v_totale::int,null,null,v_staff,null);
  if (select status from orders where id=v_oggi) <> 'chiuso' then
    raise exception 'l''ordine doveva chiudersi a saldo raggiunto';
  end if;

  select punti into v_prima from customer_points where customer_id=v_cust;
  begin
    perform redeem_points_as_payment(v_cust, v_oggi, 5, v_staff);
    raise exception 'riscatto accettato su un ordine chiuso';
  exception when check_violation then null;
  end;
  if (select punti from customer_points where customer_id=v_cust) <> v_prima then
    raise exception 'punti scalati da un riscatto fallito: il rollback non ha tenuto';
  end if;
end
\$\$;
rollback;"

echo "LOYALTY DB OK"
