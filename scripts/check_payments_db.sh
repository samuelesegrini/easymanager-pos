#!/bin/bash
set -euo pipefail

CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2
  exit 1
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

assert f "authenticated non inserisce pagamenti direttamente" \
  "select has_table_privilege('authenticated','payments','insert')"
assert t "record_payment usa security definer" \
  "select prosecdef from pg_proc where oid='public.record_payment(uuid,text,int,text,text,uuid,uuid)'::regprocedure"
assert t "order_lines congela vat_rate" \
  "select has_column_privilege('authenticated','order_lines','vat_rate','select')"

assert_sql_succeeds "record_payment somma, chiude a saldo, e la cucina non incassa" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid; v_total bigint; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_lines where submission_id=v_sub limit 1;
  select sum(unit_price_cents*quantity) into v_total from order_lines where order_id=v_order;
  if (select vat_rate from order_lines where order_id=v_order limit 1) is null then
    raise exception 'vat_rate non congelato'; end if;

  -- pagamento parziale: l'ordine resta aperto
  perform record_payment(v_order,'contanti', (v_total/2)::int, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'aperto' then
    raise exception 'ordine chiuso prima del saldo'; end if;

  -- saldo: l'ordine si chiude (tavolo libero)
  perform record_payment(v_order,'pos', (v_total - v_total/2)::int, 'TXN-1', null, v_staff, null);
  if (select status from orders where id=v_order) <> 'chiuso' then
    raise exception 'ordine non chiuso a saldo'; end if;
  if (select count(*) from payments where order_id=v_order) <> 2 then
    raise exception 'pagamenti non registrati'; end if;

  -- timbro fiscale sull'ultimo pagamento
  perform stamp_fiscal_document(v_order, 'DOC-9');
  if (select fiscal_document from payments where order_id=v_order order by created_at desc limit 1) <> 'DOC-9' then
    raise exception 'documento fiscale non timbrato'; end if;
end
\$\$;

select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
do \$\$
declare v_order uuid;
begin
  select id into v_order from orders where status='aperto' limit 1;
  begin
    perform record_payment(coalesce(v_order, gen_random_uuid()),'contanti',100,null,null,null,null);
    raise exception 'cucina ha incassato';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "PAYMENTS DB OK"
