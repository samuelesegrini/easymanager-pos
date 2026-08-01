#!/bin/bash
set -euo pipefail

# Harness della migrazione 00014_menu_editor: allergeni chiusi, esaurito di
# giornata, coperto per sala, override di riga.
#
# psql non e' installato sull'host: ogni query passa dal container Postgres che
# `supabase start` lancia, come negli altri harness.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

# -q toglie i tag di comando (BEGIN/UPDATE 1/ROLLBACK): senza, un confronto
# esatto su uno script multi-statement non sarebbe mai possibile.
db_query() { docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "$1"; }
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
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then echo "FAIL: $label -- doveva fallire" >&2; exit 1; fi
}

# 1. Allergeni: insieme chiuso. -----------------------------------------------
assert_sql_fails "un allergene fuori elenco viene rifiutato" "
begin;
update menu_items set allergens = array['pinolo'] where name = 'Margherita';
rollback;"
assert_sql_succeeds "i 14 allergeni di legge sono accettati" "
begin;
update menu_items set allergens = array['glutine','latte'] where name = 'Margherita';
update menu_items set allergens = array['glutine','crostacei','uova','pesce',
  'arachidi','soia','latte','frutta_a_guscio','sedano','senape','sesamo',
  'solfiti','lupini','molluschi'] where name = 'Margherita';
rollback;"
assert f "il registro degli allergeni scartati non e' esposto all'app" \
  "select has_table_privilege('authenticated','menu_allergen_migration_log','select')"

# 2. Esaurito di giornata. ----------------------------------------------------
assert t "un piatto segnato esaurito oggi risulta esaurito" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"
assert f "un esaurito di ieri non blocca piu' la vendita di oggi" "
begin;
update menu_items set sold_out = true, sold_out_at = now() - interval '1 day'
  where name = 'Margherita';
select is_sold_out(m.*) from menu_items m where m.name = 'Margherita';
rollback;"
assert f "riattivare il piatto cancella il timbro" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
  perform set_sold_out(id, false) from menu_items where name = 'Margherita';
end \$\$;
select sold_out_at is not null from menu_items where name = 'Margherita';
rollback;"
assert_sql_fails "il piatto esaurito oggi non entra in comanda" "
begin;
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$ begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = 'D1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
end \$\$;
rollback;"

# 3. Coperto per sala, congelato sull'ordine. ---------------------------------
# La sala di prova nasce dentro la transazione: asserire sul seed condiviso
# ('select id from tables limit 1') si romperebbe appena un altro test lascia
# un ordine aperto su quel tavolo.
assert 250 "l'ordine congela il coperto della sala all'apertura" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'C1', 2) returning id into v_table;
  perform set_config('em14.room', v_room::text, true);
  perform set_config('em14.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  update rooms set cover_charge_cents = 250 where id = current_setting('em14.room')::uuid;
  if not found then raise exception 'la sala non ha potuto impostare il coperto'; end if;
  perform set_config('em14.order', open_order(current_setting('em14.table')::uuid, 2,
    (select id from staff where name = 'Mario'))::text, true);
end \$\$;
select cover_charge_cents from orders where id = current_setting('em14.order')::uuid;
rollback;"
# "Congelato" vuol dire questo: ritoccare il listino della sala a meta' servizio
# non riscrive i conti gia' aperti.
assert 250 "il coperto ritoccato dopo l'apertura non muove l'ordine" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name) values ('Prova congelamento') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'C2', 2) returning id into v_table;
  perform set_config('em14.room', v_room::text, true);
  perform set_config('em14.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  update rooms set cover_charge_cents = 250 where id = current_setting('em14.room')::uuid;
  perform set_config('em14.order', open_order(current_setting('em14.table')::uuid, 2,
    (select id from staff where name = 'Mario'))::text, true);
  update rooms set cover_charge_cents = 400 where id = current_setting('em14.room')::uuid;
end \$\$;
select cover_charge_cents from orders where id = current_setting('em14.order')::uuid;
rollback;"
assert_sql_fails "la sala tocca il coperto, non il nome della sala" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  perform set_config('em14.room', v_room::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
update rooms set name = 'Rinominata' where id = current_setting('em14.room')::uuid;
rollback;"
# ...e il guardiano del coperto non deve aver tolto la sala all'admin.
assert_sql_succeeds "l'admin resta padrone della sala" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova coperto') returning id into v_room;
  perform set_config('em14.room', v_room::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
update rooms set name = 'Rinominata', cover_charge_cents = 150
  where id = current_setting('em14.room')::uuid;
rollback;"

# 4. Override di riga. --------------------------------------------------------
assert_sql_succeeds "con permesso prezzo_libero l'override passa e vince sul listino" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid; v_item uuid; v_name text; v_price int; v_sub uuid := gen_random_uuid();
begin
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';
  perform submit_order(v_sub, (select id from tables where name = '1'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', v_item, 'quantity', 1,
      'name_override', 'Margherita senza mozzarella',
      'price_override_cents', 500)));
  select item_name, unit_price_cents into v_name, v_price
    from order_lines where submission_id = v_sub;
  if v_name <> 'Margherita senza mozzarella' then raise exception 'nome non sovrascritto'; end if;
  if v_price <> 500 then raise exception 'prezzo non sovrascritto: %', v_price; end if;
end
\$\$;
rollback;"
assert_sql_fails "senza permesso l'override di prezzo viene rifiutato" "
begin;
update staff set permissions = array[]::text[] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  perform submit_order(gen_random_uuid(), (select id from tables where name = '2'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
end
\$\$;
rollback;"
assert_sql_succeeds "il nome si sovrascrive anche senza permesso: non tocca il denaro" "
begin;
update staff set permissions = array[]::text[] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_staff uuid;
begin
  select id into v_staff from staff where name = 'Mario';
  perform submit_order(gen_random_uuid(), (select id from tables where name = '3'), 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'name_override', 'Margherita ben cotta')));
end
\$\$;
rollback;"
# I due campi nuovi allargano la whitelist della submission di due posti, non la
# spalancano: quello che il client manda in piu' resta un errore.
assert_sql_fails "un campo riga sconosciuto resta rifiutato" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'unit_price_cents', 1)));
end
\$\$;
rollback;"
# L'override e' una deroga al momento dell'invio, non una porta per riscrivere
# il conto dopo che il piatto e' uscito.
assert_sql_fails "l'override non si puo' cambiare a riga inviata" "
begin;
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '4'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1, 'price_override_cents', 500)));
  perform set_config('em14.line',
    (select id::text from order_lines where submission_id = v_sub), true);
end
\$\$;
reset role;
update order_lines set price_override_cents = 100
  where id = current_setting('em14.line')::uuid;
rollback;"

echo "MENU EDITOR DB OK"
