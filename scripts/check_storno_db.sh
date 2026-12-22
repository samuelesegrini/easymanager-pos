#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della 00039: storno di una riga, tavoli spostati e conti uniti.
#
# Come in check_permessi_db.sh la postazione ha un `sub` nel JWT: e' cio' che
# accende turno e permessi.
source "$(dirname "$0")/db_assert.sh"

POSTAZIONE="00000000-0000-4000-8000-0000000000c1"

# La postazione, con il suo utente di autenticazione.
come() {
  local ruolo="$1" utente="${2:-$POSTAZIONE}"
  cat <<SQL
set local "request.jwt.claims" = '{"sub":"$utente","app_metadata":{"station_role":"$ruolo"}}';
set local role authenticated;
SQL
}

# Esegue un'espressione senza stamparne il risultato: in `psql -tA` anche una
# funzione `void` lascia una riga vuota, che sporcherebbe il confronto.
fai() {
  printf 'do $f$ begin perform %s; end $f$;\n' "$1"
}

# Entra con il PIN: e' cio' che fa l'app sbloccando la postazione.
entra() {
  fai "verify_pin((select id from staff where name = '$1'), '$2')"
}

# Due tavoli in una sala col coperto a 2,00 e un conto da 2 persone sul primo:
# due Bruschette (6,50 l'una), con una ricetta da 0,1 di prodotto a piatto.
scena() {
  cat <<'SQL'
do $$
declare v_room uuid; v_da uuid; v_a uuid; v_order uuid; v_sub uuid; v_line uuid;
        v_prod uuid; v_menu uuid := (select id from menu_items where name = 'Bruschetta');
begin
  delete from recipe_items where menu_item_id = v_menu;
  insert into products (name) values ('Pane 39') returning id into v_prod;
  insert into recipe_items (menu_item_id, product_id, quantity) values (v_menu, v_prod, 0.1);
  insert into rooms (name, cover_charge_cents) values ('Sala 39', 200) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'DA', 4) returning id into v_da;
  insert into tables (room_id, name, seats) values (v_room, 'A', 4) returning id into v_a;
  insert into orders (table_id, covers, cover_charge_cents) values (v_da, 2, 200) returning id into v_order;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_order) returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
    values (v_sub, v_order, v_menu, 'x', 0, 'x', 2) returning id into v_line;
  perform set_config('em39.order', v_order::text, true), set_config('em39.line', v_line::text, true),
          set_config('em39.da', v_da::text, true), set_config('em39.a', v_a::text, true),
          set_config('em39.prod', v_prod::text, true), set_config('em39.sub', v_sub::text, true);
end $$;
SQL
}

# Un secondo conto, da 3 persone e una Bruschetta, sul tavolo d'arrivo.
arrivo_occupato() {
  cat <<'SQL'
do $$
declare v_order uuid; v_sub uuid;
begin
  insert into orders (table_id, covers, cover_charge_cents)
    values (current_setting('em39.a')::uuid, 3, 200) returning id into v_order;
  insert into order_submissions (id, order_id) values (gen_random_uuid(), v_order) returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
    values (v_sub, v_order, (select id from menu_items where name = 'Bruschetta'), 'x', 0, 'x', 1);
  perform set_config('em39.arrivo', v_order::text, true);
end $$;
SQL
}

O="current_setting('em39.order')::uuid"
L="current_setting('em39.line')::uuid"
A="current_setting('em39.a')::uuid"
P="current_setting('em39.prod')::uuid"
B="current_setting('em39.arrivo')::uuid"

# 1. LO STORNO ---------------------------------------------------------------

assert "1|-0.10|650|sbagliato" "storno parziale: riga, magazzino e registro" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
$(fai "void_order_line($L, 1, ' sbagliato ')")
reset role;
select (select quantity from order_lines where id = $L) || '|' ||
       (select round(sum(quantity), 2) from stock_movements where product_id = $P) || '|' ||
       (select amount_cents || '|' || (detail->>'motivo') from action_log
         where action = 'storno' and order_id = $O);
rollback;"

assert "0|0.00|aperto" "stornata a pezzi fino in fondo: riga via, magazzino pari, conto aperto" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
$(fai "void_order_line($L, 1, 'x')")
$(fai "void_order_line($L, 1, 'x')")
reset role;
select (select count(*) from order_lines where order_id = $O) || '|' ||
       (select round(sum(quantity), 2) from stock_movements where product_id = $P) || '|' ||
       (select status from orders where id = $O);
rollback;"

assert "-0.20" "un piatto gia' in lavorazione e' merce consumata" "
begin;
$(scena)
update order_lines set status = 'in_preparazione' where id = $L;
$(come cassa)
$(entra Anna 2222)
$(fai "void_order_line($L, 2, 'rimandato')")
reset role;
select round(sum(quantity), 2) from stock_movements where product_id = $P;
rollback;"

assert "1|1|-0.20|0" "un menu' composto si storna con le sue scelte" "
begin;
$(scena)
insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity, parent_line_id)
  select submission_id, order_id, menu_item_id, 'x', 0, 'x', 2, id from order_lines where id = $L;
$(come cassa)
$(entra Anna 2222)
$(fai "void_order_line($L, 1, 'x')")
reset role;
create temp table dopo as
  select string_agg(quantity::text, '|') as righe,
         (select round(sum(quantity), 2) from stock_movements where product_id = $P) as merce
    from order_lines where order_id = $O;
$(come cassa)
$(fai "void_order_line($L, 1, 'x')")
reset role;
select righe || '|' || merce || '|' || (select count(*) from order_lines where order_id = $O) from dopo;
rollback;"

assert_sql_fails_with 23514 "una scelta non si storna da sola" "
begin;
$(scena)
insert into order_lines (id, submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity, parent_line_id)
  select '00000000-0000-4000-8000-000000000039', submission_id, order_id, menu_item_id, 'x', 0, 'x', 2, id from order_lines where id = $L;
$(come cassa)
$(entra Anna 2222)
select void_order_line('00000000-0000-4000-8000-000000000039', 1, 'x');
rollback;"

assert_sql_fails_with 42501 "un cameriere non storna" "
begin;
$(scena)
$(come sala)
$(entra Mario 1111)
select void_order_line($L, 1, 'x');
rollback;"

assert_sql_fails_with 42501 "senza turno non si storna" "
begin;
$(scena)
$(come cassa)
select void_order_line($L, 1, 'x');
rollback;"

for caso in "1, '  '|senza motivo" "0, 'x'|zero pezzi" "3, 'x'|piu' pezzi di quelli ordinati"; do
  assert_sql_fails_with 23514 "storno rifiutato: ${caso#*|}" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
select void_order_line($L, ${caso%|*});
rollback;"
done

# 13,00 di piatti + 4,00 di coperto = 17,00: tolto un piatto restano 10,50.
assert_sql_fails_with 23514 "sotto quanto gia' incassato e' un reso" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
$(fai "record_payment($O, 'contanti', 1050, null, null, null, null)")
select void_order_line($L, 1, 'x');
rollback;"

assert "1" "con un acconto piu' basso lo storno passa" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
$(fai "record_payment($O, 'contanti', 1000, null, null, null, null)")
$(fai "void_order_line($L, 1, 'x')")
select quantity from order_lines where id = $L;
rollback;"

assert_sql_fails_with 23514 "lo sconto non puo' superare il conto che resta" "
begin;
$(scena)
$(come cassa)
$(entra Anna 2222)
$(fai "apply_order_discount($O, 1100, null, 'x')")
select void_order_line($L, 1, 'x');
rollback;"

# 2. SPOSTARE ----------------------------------------------------------------

assert "A|2|DA>A" "il conto si sposta, e il registro dice da dove" "
begin;
$(scena)
$(come sala)
$(entra Mario 1111)
$(fai "move_order($O, $A, false)")
reset role;
select t.name || '|' || o.covers || '|' ||
       (select (detail->>'da') || '>' || (detail->>'a') from action_log
         where action = 'spostamento' and order_id = $O)
  from orders o join tables t on t.id = o.table_id where o.id = $O;
rollback;"

assert_sql_fails_with 42501 "senza turno non si sposta" "
begin;
$(scena)
$(come sala)
select move_order($O, $A, false);
rollback;"

assert_sql_fails_with 42501 "la cucina non sposta tavoli" "
begin;
$(scena)
$(come cucina)
$(entra Mario 1111)
select move_order($O, $A, false);
rollback;"

assert_sql_fails_with 23514 "spostare su un tavolo che si e' riempito non unisce per sorpresa" "
begin;
$(scena)
$(arrivo_occupato)
$(come sala)
$(entra Mario 1111)
select move_order($O, $A, false);
rollback;"

assert_sql_fails_with 23514 "unire a un tavolo che si e' liberato non riesce" "
begin;
$(scena)
$(come sala)
$(entra Mario 1111)
select move_order($O, $A, true);
rollback;"

assert_sql_fails_with 23514 "un conto non va al banco" "
begin;
$(scena)
update rooms set is_counter = true where id = (select room_id from tables where id = $A);
insert into rooms (name) values ('Sala vera 39');
update tables set room_id = (select id from rooms where name = 'Sala vera 39')
 where id = current_setting('em39.da')::uuid;
$(come sala)
$(entra Mario 1111)
select move_order($O, $A, false);
rollback;"

# 3. UNIRE -------------------------------------------------------------------

# 3 Bruschette (19,50) e 5 coperti da 2,00: 29,50.
assert "5|2950|annullato|0" "uniti: persone e piatti sommati, il conto di prima vuoto" "
begin;
$(scena)
$(arrivo_occupato)
$(come sala)
$(entra Mario 1111)
$(fai "move_order($O, $A, true)")
reset role;
select o.covers || '|' ||
       (select sum(unit_price_cents * quantity) from order_lines where order_id = o.id)
         + o.covers * o.cover_charge_cents || '|' ||
       (select status from orders where id = $O) || '|' ||
       (select count(*) from order_lines where order_id = $O)
  from orders o where o.id = $B;
rollback;"

assert_sql_fails_with 23514 "un conto con incassi non si unisce" "
begin;
$(scena)
$(arrivo_occupato)
$(come cassa)
$(entra Anna 2222)
$(fai "record_payment($O, 'contanti', 100, null, null, null, null)")
select move_order($O, $A, true);
rollback;"

assert_sql_fails_with 23514 "un conto scontato non si unisce" "
begin;
$(scena)
$(arrivo_occupato)
$(come cassa)
$(entra Anna 2222)
$(fai "apply_order_discount($O, 100, null, 'x')")
select move_order($O, $A, true);
rollback;"

assert f "anon non storna" "select has_function_privilege('anon','void_order_line(uuid,int,text)','execute')"
assert f "anon non sposta" "select has_function_privilege('anon','move_order(uuid,uuid,boolean)','execute')"

echo "STORNO E SPOSTAMENTO DB OK"
