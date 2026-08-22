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

# --- Permessi -------------------------------------------------------------

assert f "authenticated non scrive assegnazioni mancia a mano" \
  "select has_table_privilege('authenticated','tip_allocations','insert')"
assert t "solo l'admin cambia la regola di distribuzione" \
  "select count(*)=1 from pg_policies
    where tablename='tip_settings' and policyname='admin_tip_settings'"

# --- Lo sconto abbatte il dovuto, e il server lo sa -----------------------
#
# È il punto per cui lo sconto deve stare sul database e non solo in cassa: se
# `record_payment` non lo sottraesse, il conto non si chiuderebbe mai e il tavolo
# resterebbe occupato per sempre.
assert_sql_succeeds "lo sconto chiude il conto al netto, non al lordo" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_sub uuid := gen_random_uuid(); v_status text;
begin
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  insert into orders (table_id, channel, covers, cover_charge_cents, waiter_id, status)
    values (v_table, 'sala', 2, 0, v_staff, 'aperto') returning id into v_order;
  insert into order_submissions (id, order_id) values (v_sub, v_order);
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, vat_rate, quantity, course, status)
    values (v_sub, v_order, v_item, 'Margherita', 1000, 'cucina', 10.00, 1, 1, 'inviata');

  -- Conto da 10,00, sconto di 2,00: il dovuto è 8,00.
  perform apply_order_discount(v_order, 200, v_staff, 'prova');

  perform record_payment(v_order, 'contanti', 800, null, null, v_staff, null);
  select status into v_status from orders where id = v_order;
  if v_status <> 'chiuso' then
    raise exception 'con lo sconto il conto doveva chiudersi a 8,00 (stato: %)', v_status;
  end if;
end \$\$;
rollback;"

assert_sql_succeeds "non si sconta sotto quanto è già stato incassato" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  insert into orders (table_id, channel, covers, cover_charge_cents, waiter_id, status)
    values (v_table, 'sala', 2, 0, v_staff, 'aperto') returning id into v_order;
  insert into order_submissions (id, order_id) values (v_sub, v_order);
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, vat_rate, quantity, course, status)
    values (v_sub, v_order, v_item, 'Margherita', 1000, 'cucina', 10.00, 1, 1, 'inviata');

  perform record_payment(v_order, 'contanti', 900, null, null, v_staff, null);
  begin
    perform apply_order_discount(v_order, 500, v_staff, null);
    raise exception 'uno sconto sotto l''incassato doveva essere rifiutato';
  exception when sqlstate '23514' then
    null;   -- atteso
  end;
end \$\$;
rollback;"

# --- La mancia non è un corrispettivo ------------------------------------
#
# Non entra fra i pagamenti: se ci entrasse, i pagamenti non pareggerebbero più
# il totale del documento e la RT rifiuterebbe l'emissione.
assert_sql_succeeds "la mancia non tocca i pagamenti e va tutta al cameriere" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_sub uuid := gen_random_uuid();
  v_pagamenti int; v_mancia int; v_quote int; v_al_cameriere int;
begin
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  update tip_settings set distribution = 'cameriere';

  insert into orders (table_id, channel, covers, cover_charge_cents, waiter_id, status)
    values (v_table, 'sala', 2, 0, v_staff, 'aperto') returning id into v_order;
  insert into order_submissions (id, order_id) values (v_sub, v_order);
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, vat_rate, quantity, course, status)
    values (v_sub, v_order, v_item, 'Margherita', 1000, 'cucina', 10.00, 1, 1, 'inviata');

  perform record_tip(v_order, 500, v_staff);

  select count(*) into v_pagamenti from payments where order_id = v_order;
  if v_pagamenti <> 0 then
    raise exception 'la mancia non deve comparire fra i pagamenti (trovati %)', v_pagamenti;
  end if;

  select tip_cents into v_mancia from orders where id = v_order;
  if v_mancia <> 500 then raise exception 'mancia non registrata sull''ordine: %', v_mancia; end if;

  select count(*), coalesce(sum(amount_cents), 0) into v_quote, v_al_cameriere
    from tip_allocations where order_id = v_order and staff_id = v_staff;
  if v_quote <> 1 or v_al_cameriere <> 500 then
    raise exception 'la mancia doveva andare tutta al cameriere (% quote, % cent)', v_quote, v_al_cameriere;
  end if;
end \$\$;
rollback;"

assert_sql_succeeds "divisa equamente, la somma delle quote fa esattamente la mancia" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid;
  v_order uuid; v_sub uuid := gen_random_uuid();
  v_attivi int; v_somma int; v_quote int;
begin
  select id into v_table from tables where name='3';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';

  update tip_settings set distribution = 'equa';
  select count(*) into v_attivi from staff where active;

  insert into orders (table_id, channel, covers, cover_charge_cents, waiter_id, status)
    values (v_table, 'sala', 2, 0, v_staff, 'aperto') returning id into v_order;
  insert into order_submissions (id, order_id) values (v_sub, v_order);
  insert into order_lines (submission_id, order_id, menu_item_id, item_name,
                           unit_price_cents, department, vat_rate, quantity, course, status)
    values (v_sub, v_order, v_item, 'Margherita', 1000, 'cucina', 10.00, 1, 1, 'inviata');

  -- 100 centesimi fra N persone: un importo che quasi mai divide esatto.
  perform record_tip(v_order, 100, v_staff);

  select count(*), coalesce(sum(amount_cents), 0) into v_quote, v_somma
    from tip_allocations where order_id = v_order;
  if v_somma <> 100 then
    raise exception 'le quote sommano % invece di 100: un centesimo si è perso', v_somma;
  end if;
  if v_quote > v_attivi then
    raise exception 'più quote (%) che personale attivo (%)', v_quote, v_attivi;
  end if;
end \$\$;
rollback;"

echo "check_mancia_sconto_db OK"
