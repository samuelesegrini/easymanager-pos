#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00028_magazzino_costo: il residuo FIFO, il valore del
# magazzino, il food cost che non finge, e chi puo' registrare cosa.
source "$(dirname "$0")/db_assert.sh"

# Un prodotto nuovo dentro la transazione, cosi' le asserzioni non dipendono da
# cosa hanno lasciato le altre suite. Lascia il prodotto in em28.prod.
prepara_prodotto() {
  cat <<'SQL'
do $$
declare v_id uuid;
begin
  insert into products (name, unit, min_stock) values ('Farina test', 'kg', 5)
    returning id into v_id;
  perform set_config('em28.prod', v_id::text, true);
end $$;
SQL
}

# Due carichi a prezzi diversi, il piu' vecchio prima. created_at esplicito:
# la FIFO ordina per quello, e due insert nella stessa transazione avrebbero lo
# stesso now().
due_carichi() {
  cat <<'SQL'
do $$
declare v_prod uuid := current_setting('em28.prod')::uuid;
begin
  insert into stock_movements (product_id, quantity, kind, expiry, unit_cost_cents, created_at)
  values (v_prod, 10, 'carico', '2026-09-01', 100, now() - interval '2 days');
  insert into stock_movements (product_id, quantity, kind, expiry, unit_cost_cents, created_at)
  values (v_prod, 10, 'carico', '2026-12-01', 200, now() - interval '1 day');
end $$;
SQL
}

# 1. IL RESIDUO FIFO ----------------------------------------------------------

assert "10|10" "senza consumi il residuo e' tutto il caricato" "
begin;
$(prepara_prodotto)
$(due_carichi)
select string_agg(residuo::text, '|' order by expiry)
  from lot_residuals where product_id = current_setting('em28.prod')::uuid;
rollback;"

# Il caso vero: si consuma, e il primo entrato e' il primo a sparire.
assert "0|8" "consumando 12 il lotto vecchio si azzera e il nuovo resta 8" "
begin;
$(prepara_prodotto)
$(due_carichi)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, -12, 'scarico');
select string_agg(residuo::text, '|' order by expiry)
  from lot_residuals where product_id = current_setting('em28.prod')::uuid;
rollback;"

# 2. LE SCADENZE SMETTONO DI MENTIRE -----------------------------------------
# Il difetto che questa migrazione chiude: prima il lotto consumato restava in
# elenco con la quantita' CARICATA, per sempre.

assert 1 "un lotto finito sparisce dalle scadenze" "
begin;
$(prepara_prodotto)
$(due_carichi)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, -12, 'scarico');
select count(*) from expiring_lots where product_id = current_setting('em28.prod')::uuid;
rollback;"

assert 8 "...e quello vivo mostra il residuo, non il caricato" "
begin;
$(prepara_prodotto)
$(due_carichi)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, -12, 'scarico');
select quantity from expiring_lots where product_id = current_setting('em28.prod')::uuid;
rollback;"

# 3. IL COSTO E IL VALORE -----------------------------------------------------

assert 150 "senza consumi il costo e' la media dei due lotti" "
begin;
$(prepara_prodotto)
$(due_carichi)
select costo_unitario_cents from product_cost
 where product_id = current_setting('em28.prod')::uuid;
rollback;"

# Il punto del FIFO applicato al costo: consumato il lotto da 1,00 resta solo
# quello da 2,00, e il magazzino vale quello.
assert 200 "consumato il lotto vecchio, il costo diventa quello del nuovo" "
begin;
$(prepara_prodotto)
$(due_carichi)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, -12, 'scarico');
select costo_unitario_cents from product_cost
 where product_id = current_setting('em28.prod')::uuid;
rollback;"

assert 1600 "il valore del magazzino e' residuo per costo" "
begin;
$(prepara_prodotto)
$(due_carichi)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, -12, 'scarico');
select valore_cents from product_cost
 where product_id = current_setting('em28.prod')::uuid;
rollback;"

# Nullo vuol dire «non lo so», ed e' un'informazione. Uno zero sarebbe una bugia
# che si propaga fino al food cost.
assert t "un carico senza prezzo lascia il costo nullo, non zero" "
begin;
$(prepara_prodotto)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, 5, 'carico');
select costo_unitario_cents is null from product_cost
 where product_id = current_setting('em28.prod')::uuid;
rollback;"

# 4. IL FOOD COST NON FINGE ---------------------------------------------------

assert "2|1" "un piatto con un ingrediente senza prezzo lo dichiara" "
begin;
$(prepara_prodotto)
$(due_carichi)
do \$\$
declare v_senza uuid; v_piatto uuid;
begin
  insert into products (name, unit) values ('Sale test', 'kg') returning id into v_senza;
  insert into stock_movements (product_id, quantity, kind) values (v_senza, 3, 'carico');
  select id into v_piatto from menu_items where name = 'Bruschetta';
  insert into recipe_items (menu_item_id, product_id, quantity)
  values (v_piatto, current_setting('em28.prod')::uuid, 0.2), (v_piatto, v_senza, 0.01);
  perform set_config('em28.piatto', v_piatto::text, true);
end \$\$;
select ingredienti || '|' || ingredienti_con_prezzo from dish_cost
 where menu_item_id = current_setting('em28.piatto')::uuid;
rollback;"

# 5. CHI PUO' REGISTRARE COSA ------------------------------------------------

assert_sql_succeeds "la cucina registra uno scarico: e' li' che lo spreco accade" "
begin;
$(prepara_prodotto)
insert into stock_movements (product_id, quantity, kind)
values (current_setting('em28.prod')::uuid, 10, 'carico');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
set local role authenticated;
select record_movement(current_setting('em28.prod')::uuid, -1, null, null,
                       'scarico', null, null);
rollback;"

assert_sql_fails_with 42501 "...ma un carico no: quello tocca il valore" "
begin;
$(prepara_prodotto)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
set local role authenticated;
select record_movement(current_setting('em28.prod')::uuid, 5, null, null,
                       'carico', null, 100);
rollback;"

assert_sql_fails_with 42501 "la sala non movimenta il magazzino affatto" "
begin;
$(prepara_prodotto)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select record_movement(current_setting('em28.prod')::uuid, -1, null, null,
                       'scarico', null, null);
rollback;"

assert_sql_fails_with 23514 "un costo su uno scarico non vuol dire niente" "
begin;
$(prepara_prodotto)
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
select record_movement(current_setting('em28.prod')::uuid, -1, null, null,
                       'scarico', null, 100);
rollback;"

# 6. IL CONFINE ---------------------------------------------------------------

assert f "anon non legge il valore del magazzino" \
  "select has_table_privilege('anon','product_cost','select')"
assert f "anon non legge il food cost" \
  "select has_table_privilege('anon','dish_cost','select')"
assert t "authenticated li legge: e' il titolare che deve guardarli" \
  "select has_table_privilege('authenticated','dish_cost','select')"

# La vecchia arita' non deve restare in giro: PostgREST risolve per arita', e un
# client vecchio continuerebbe a scrivere carichi senza costo in silenzio.
assert 1 "di record_movement ne esiste una sola versione" \
  "select count(*) from pg_proc where proname = 'record_movement'"

echo "OK: 00028_magazzino_costo"
