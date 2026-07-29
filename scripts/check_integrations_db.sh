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

assert f "authenticated non scrive gli eventi webhook" \
  "select has_table_privilege('authenticated','webhook_events','insert')"
assert t "import_external_order usa security definer" \
  "select prosecdef from pg_proc where oid='public.import_external_order(text,text,text,int,text,jsonb)'::regprocedure"
assert t "ordini e prenotazioni hanno l'identita esterna unica" \
  "select count(*)=2 from pg_constraint
    where conname in ('orders_external_identity','reservations_external_identity')"

# Il cuore: un ordine delivery arriva senza tavolo, con prezzi congelati dal trigger,
# e riceverlo due volte non lo duplica.
assert_sql_succeeds "import ordine delivery: senza tavolo, congelato, idempotente" "
begin;
select set_config('request.jwt.claims','{\"role\":\"service_role\"}', true);
do \$\$
declare
  v_item uuid; v_first uuid; v_second uuid; v_lines jsonb; v_ref text := 'DLV-TEST-1';
  v_count int; v_dep text; v_price int;
begin
  select id, department into v_item, v_dep from menu_items where name='Margherita';
  -- il portale parla con codici suoi: la mappa li traduce
  insert into external_menu_map (source, external_ref, menu_item_id)
    values ('deliverect','SKU-MARGHERITA', v_item)
    on conflict do nothing;
  v_lines := jsonb_build_array(jsonb_build_object(
    'external_item_ref','SKU-MARGHERITA','quantity',2,'note','senza basilico'));

  v_first := import_external_order('deliverect', v_ref, 'delivery', 2, 'Mario Rossi', v_lines);
  if (select table_id from orders where id=v_first) is not null then
    raise exception 'ordine delivery ha un tavolo';
  end if;
  if (select channel from orders where id=v_first) <> 'delivery' then
    raise exception 'canale errato';
  end if;
  -- il trigger di snapshot deve aver valorizzato prezzo, reparto e IVA
  select unit_price_cents, department into v_price, v_dep from order_lines where order_id=v_first;
  if v_price is null or v_price <= 0 or v_dep is null then
    raise exception 'riga importata senza snapshot (prezzo % reparto %)', v_price, v_dep;
  end if;
  if (select note from order_lines where order_id=v_first) <> 'senza basilico' then
    raise exception 'nota persa nell import';
  end if;

  -- Stesso evento due volte (i portali riprovano): un solo ordine.
  v_second := import_external_order('deliverect', v_ref, 'delivery', 2, 'Mario Rossi', v_lines);
  if v_second <> v_first then raise exception 'import non idempotente'; end if;
  select count(*) into v_count from order_lines where order_id=v_first;
  if v_count <> 1 then raise exception 'righe duplicate dal retry: %', v_count; end if;

  -- Un piatto non mappato non si inventa: solleva.
  begin
    perform import_external_order('deliverect','DLV-TEST-2','delivery',1,'X',
      jsonb_build_array(jsonb_build_object('external_item_ref','SKU-IGNOTO','quantity',1)));
    raise exception 'piatto non mappato accettato';
  exception when foreign_key_violation then null;
  end;
end
\$\$;
rollback;"

assert_sql_succeeds "l'ordine importato scarica il magazzino come uno interno" "
begin;
select set_config('request.jwt.claims','{\"role\":\"service_role\"}', true);
do \$\$
declare v_item uuid; v_prod uuid; v_before numeric; v_after numeric;
begin
  select id into v_item from menu_items where name='Margherita';
  select product_id into v_prod from recipe_items where menu_item_id=v_item limit 1;
  select giacenza into v_before from product_stock where product_id=v_prod;
  insert into external_menu_map (source, external_ref, menu_item_id)
    values ('deliverect','SKU-M2', v_item) on conflict do nothing;
  perform import_external_order('deliverect','DLV-STOCK-1','delivery',1,'Y',
    jsonb_build_array(jsonb_build_object('external_item_ref','SKU-M2','quantity',3)));
  select giacenza into v_after from product_stock where product_id=v_prod;
  if v_after >= v_before then
    raise exception 'ordine delivery non ha scaricato il magazzino (% -> %)', v_before, v_after;
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "import prenotazione esterna: senza tavolo, in agenda, idempotente" "
begin;
select set_config('request.jwt.claims','{\"role\":\"service_role\"}', true);
do \$\$
declare v_a uuid; v_b uuid; v_start timestamptz := now() + interval '2 days';
begin
  v_a := import_external_reservation('thefork','TF-1','Anna Bianchi','333',
                                     v_start, v_start + interval '2 hours', 4, 'vicino finestra');
  if (select table_id from reservations where id=v_a) is not null then
    raise exception 'prenotazione esterna arriva con un tavolo gia assegnato';
  end if;
  if not exists (select 1 from reservations_day where id = v_a) then
    raise exception 'prenotazione esterna non compare in agenda';
  end if;
  v_b := import_external_reservation('thefork','TF-1','Anna Bianchi','333',
                                     v_start, v_start + interval '2 hours', 4, 'vicino finestra');
  if v_b <> v_a then raise exception 'import prenotazione non idempotente'; end if;
end
\$\$;
rollback;"

assert_sql_succeeds "una postazione non puo' importare dall'esterno" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"},\"role\":\"authenticated\"}', true);
set local role authenticated;
do \$\$
begin
  begin
    perform import_external_order('deliverect','DLV-X','delivery',1,'Z','[]'::jsonb);
    raise exception 'la cassa ha importato un ordine esterno';
  exception when insufficient_privilege then null;
  end;
  begin
    perform import_external_reservation('thefork','TF-X','A',null,now(),now()+interval '1 hour',2,null);
    raise exception 'la cassa ha importato una prenotazione esterna';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "INTEGRATIONS DB OK"
