#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00024_menu_composto: cardinalita' delle scelte,
# prezzo tutto sul contenitore, righe figlie in cucina.
source "$(dirname "$0")/db_assert.sh"

# Un menu' di lavoro finto: contenitore a 12,00 €, un gruppo "Primo" con due
# opzioni (una con supplemento), obbligatorio e unico. Lascia il piatto in
# em24.menu e il gruppo in em24.gruppo.
prepara_combo() {
  cat <<'SQL'
do $$
declare v_cat uuid; v_menu uuid; v_gruppo uuid;
begin
  select id into v_cat from menu_categories limit 1;
  insert into menu_items (category_id, name, price_cents, department)
    values (v_cat, 'Menu di lavoro', 1200, 'cucina') returning id into v_menu;
  insert into combo_groups (menu_item_id, name, min_choices, max_choices)
    values (v_menu, 'Primo', 1, 1) returning id into v_gruppo;
  insert into combo_options (group_id, menu_item_id, price_delta_cents)
    select v_gruppo, id, 0 from menu_items where name = 'Bruschetta';
  insert into combo_options (group_id, menu_item_id, price_delta_cents)
    select v_gruppo, id, 200 from menu_items where name = 'Margherita';
  perform set_config('em24.menu', v_menu::text, true);
  perform set_config('em24.gruppo', v_gruppo::text, true);
end $$;
SQL
}

# La scelta della Margherita (+2,00), nella forma che submit_order accetta.
scelta_margherita() {
  cat <<'SQL'
jsonb_build_array(jsonb_build_object(
  'group_id', current_setting('em24.gruppo'),
  'menu_item_id', (select id from menu_items where name = 'Margherita')))
SQL
}

# 1. CARDINALITA' -------------------------------------------------------------
assert_sql_fails_with 23514 "un gruppo che ammette meno del minimo non si crea" "
begin;
insert into combo_groups (menu_item_id, name, min_choices, max_choices)
  values ((select id from menu_items limit 1), 'Impossibile', 3, 1);
rollback;"

assert_sql_fails_with 23514 "un gruppo che non ammette scelte non si crea" "
begin;
insert into combo_groups (menu_item_id, name, min_choices, max_choices)
  values ((select id from menu_items limit 1), 'Nessuna', 0, 0);
rollback;"

assert_sql_fails_with 23514 "una scelta mancante viene rifiutata" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em24.menu')::uuid, '[]'::jsonb);
rollback;"

assert_sql_fails_with 23514 "due scelte dove ne e' ammessa una vengono rifiutate" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em24.menu')::uuid, jsonb_build_array(
  jsonb_build_object('group_id', current_setting('em24.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Bruschetta')),
  jsonb_build_object('group_id', current_setting('em24.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Margherita'))));
rollback;"

assert_sql_fails_with 23514 "un'opzione che non appartiene al piatto viene rifiutata" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em24.menu')::uuid, jsonb_build_array(
  jsonb_build_object('group_id', current_setting('em24.gruppo'),
                     'menu_item_id', (select id from menu_items where name = 'Tiramisu'))));
rollback;"

assert_sql_fails_with 23514 "una scelta malformata viene rifiutata" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em24.menu')::uuid,
  jsonb_build_array(jsonb_build_object('group_id', current_setting('em24.gruppo'))));
rollback;"

assert 200 "il supplemento dell'opzione scelta entra nel delta" "
begin;
$(prepara_combo)
select combo_delta(current_setting('em24.menu')::uuid, $(scelta_margherita));
rollback;"

assert 0 "un piatto senza gruppi ha delta zero e non pretende scelte" "
select combo_delta((select id from menu_items where name = 'Bruschetta'), '[]'::jsonb);"

# Un gruppo facoltativo (min 0) fa il poke: si puo' non scegliere niente.
assert 0 "un gruppo facoltativo accetta zero scelte" "
begin;
$(prepara_combo)
update combo_groups set min_choices = 0, max_choices = 3
 where id = current_setting('em24.gruppo')::uuid;
select combo_delta(current_setting('em24.menu')::uuid, '[]'::jsonb);
rollback;"

# 2. PREZZO: TUTTO SUL CONTENITORE -------------------------------------------
assert 1400 "il prezzo del menu' e' contenitore piu' supplementi" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em24.sub')::uuid and parent_line_id is null;
rollback;"

assert 0 "la riga figlia non ha prezzo proprio: il prezzo sta sul contenitore" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '2'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em24.sub')::uuid and parent_line_id is not null;
rollback;"

# 3. LA CUCINA VEDE COSA DEVE FARE -------------------------------------------
assert t "la riga figlia arriva in cucina, col suo reparto e col suo padre" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '3'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select exists (
  select 1 from kitchen_lines k
   where k.item_name = 'Margherita' and k.parent_line_id is not null
     and k.id in (select id from order_lines
                   where submission_id = current_setting('em24.sub')::uuid));
rollback;"

assert 2 "due menu' fanno due porzioni della scelta, non una" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '4'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 2,
      'choices', $(scelta_margherita))));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select quantity from order_lines
 where submission_id = current_setting('em24.sub')::uuid and parent_line_id is not null;
rollback;"

# 4. UN PIATTO NORMALE RESTA NORMALE -----------------------------------------
assert 0 "un piatto senza gruppi non genera figlie" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'D1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select count(*) from order_lines
 where submission_id = current_setting('em24.sub')::uuid and parent_line_id is not null;
rollback;"

# Un menu' composto inviato senza scelte non entra in comanda mezzo vuoto.
assert_sql_fails_with 23514 "un menu' composto senza scelte non parte" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1)));
end \$\$;
rollback;"

# Lo scarico di magazzino e il routing di reparto valgono sulle figlie perche'
# sono piatti veri: un ingrediente esaurito ferma il menu' che lo contiene.
assert_sql_fails "un ingrediente esaurito blocca il menu' composto" "
begin;
$(prepara_combo)
do \$\$ begin
  perform set_sold_out(id, true) from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
end \$\$;
rollback;"

# 5. LA COMPOSIZIONE NON SI RISCRIVE A RIGA INVIATA ---------------------------
assert_sql_fails "il supplemento non si cambia dopo l'invio" "
begin;
$(prepara_combo)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
  perform set_config('em24.riga',
    (select id::text from order_lines
      where submission_id = v_sub and parent_line_id is null), true);
end \$\$;
reset role;
update order_lines set combo_delta_cents = 0
 where id = current_setting('em24.riga')::uuid;
rollback;"

# I listini valgono anche sul contenitore: il supplemento si somma dopo.
assert 700 "il contenitore prende il prezzo di listino, e il supplemento si somma" "
begin;
$(prepara_combo)
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, is_default) values ('Pranzo prova', true)
    returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    values (v_list, current_setting('em24.menu')::uuid, 500);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = '2'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('em24.menu'), 'quantity', 1,
      'choices', $(scelta_margherita))));
  perform set_config('em24.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em24.sub')::uuid and parent_line_id is null;
rollback;"

# Su una INSERT la RLS solleva invece di filtrare: si pretende l'SQLSTATE.
assert_sql_fails_with 42501 "i menu' composti non si configurano da una postazione non admin" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
insert into combo_groups (menu_item_id, name)
  values ((select id from menu_items limit 1), 'Abusivo');
rollback;"

assert_sql_succeeds "...e l'admin li configura" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
insert into combo_groups (menu_item_id, name)
  values ((select id from menu_items limit 1), 'Legittimo');
rollback;"

echo "COMBO DB OK"
