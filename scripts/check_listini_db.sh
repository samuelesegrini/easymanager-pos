#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00018_listini: risoluzione del listino, prezzo
# efficace, congelamento sull'ordine, permesso per il cambio a mano.
source "$(dirname "$0")/db_assert.sh"

# 1. RISOLUZIONE ---------------------------------------------------------------
# Le prove sulla risoluzione usano un ISTANTE FISSO, non `now()`.
#
# Non e' pignoleria: `resolve_price_list` ragiona in `Europe/Rome`, la sessione
# psql del container e' in UTC, e fra le 00:00 e le 02:00 di Roma le due si
# trovano in due giorni diversi. Con `now()` questo harness passava di giorno e
# falliva di notte — e' successo davvero, in una verifica notturna. Qui si prova
# la regola, non l'orologio: l'orologio lo si fissa.
#
# 2026-01-07 e' un mercoledi' (isodow = 3), 13:00 a Roma (CET, +01 a gennaio).
ISTANTE="timestamptz '2026-01-07 13:00:00+01'"
MERCOLEDI=3
GIOVEDI=4

assert t "il listino di canale batte quello di default" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, channel) values ('Delivery', 'delivery');
select resolve_price_list('delivery', $ISTANTE)
     = (select id from price_lists where name = 'Delivery');
rollback;"

assert t "in sala vince la fascia oraria quando ci si cade dentro" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, active_from, active_to)
  values ('Pranzo', time '12:00', time '15:00');
select resolve_price_list('sala', $ISTANTE)
     = (select id from price_lists where name = 'Pranzo');
rollback;"

assert t "fuori dalla fascia si ricade sul default" "
begin;
insert into price_lists (name, is_default) values ('Base', true);
insert into price_lists (name, active_from, active_to)
  values ('Notte', time '03:00', time '03:01');
select resolve_price_list('sala', $ISTANTE)
     = (select id from price_lists where name = 'Base');
rollback;"

# Una fascia che scavalca la mezzanotte (22:00-02:00) e' quella che un confronto
# `between` sbaglia in silenzio: le 23 ci stanno dentro, le 13 no.
assert "t|f" "una fascia a cavallo di mezzanotte contiene le 23 e non le 13" "
begin;
insert into price_lists (name, active_from, active_to)
  values ('Dopocena', time '22:00', time '02:00');
select concat_ws('|',
  resolve_price_list('sala', timestamptz '2026-01-07 23:00:00+01') is not null,
  resolve_price_list('sala', $ISTANTE) is not null);
rollback;"

# Il giorno lo decide il fuso del locale, non quello della sessione: un listino
# di giovedi' non vale il mercoledi', a qualunque ora si guardi.
assert t "un listino ristretto a certi giorni non vale negli altri" "
begin;
insert into price_lists (name, weekdays) values ('Solo giovedi', array[$GIOVEDI]);
select resolve_price_list('sala', $ISTANTE) is null;
rollback;"

assert t "...e vale nel suo" "
begin;
insert into price_lists (name, weekdays) values ('Solo mercoledi', array[$MERCOLEDI]);
select resolve_price_list('sala', $ISTANTE)
     = (select id from price_lists where name = 'Solo mercoledi');
rollback;"

# La prova che l'harness prima sbagliava: a mezzanotte e mezza di Roma la
# sessione UTC e' ancora al giorno prima. La regola deve seguire Roma.
assert t "a mezzanotte e mezza di Roma vale il giorno di Roma, non quello UTC" "
begin;
insert into price_lists (name, weekdays) values ('Solo giovedi', array[$GIOVEDI]);
select resolve_price_list('sala', timestamptz '2026-01-08 00:30:00+01')
     = (select id from price_lists where name = 'Solo giovedi');
rollback;"

assert t "senza nemmeno un listino si torna al prezzo di menu, non a null-panic" "
begin;
delete from price_list_items; delete from price_lists;
select resolve_price_list('sala', now()) is null;
rollback;"

# 2. PREZZO EFFICACE -----------------------------------------------------------
assert 500 "l'override del listino vince sul prezzo di menu" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name) values ('Prova') returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
  perform set_config('em18.list', v_list::text, true);
end \$\$;
select effective_price(m.*, current_setting('em18.list')::uuid)
  from menu_items m where m.name = 'Margherita';
rollback;"

assert t "un piatto senza override tiene il prezzo di menu" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name) values ('Vuoto') returning id into v_list;
  perform set_config('em18.list', v_list::text, true);
end \$\$;
select effective_price(m.*, current_setting('em18.list')::uuid) = m.price_cents
  from menu_items m where m.name = 'Margherita';
rollback;"

assert t "listino nullo = prezzo di menu" "
select effective_price(m.*, null) = m.price_cents
  from menu_items m where m.name = 'Margherita';"

# 3. CONGELAMENTO SULL'ORDINE --------------------------------------------------
# Il tavolo di prova nasce dentro la transazione: asserire sul seed condiviso si
# romperebbe appena un'altra suite lascia un ordine aperto su quel tavolo.
prepara_tavolo() {
  cat <<'SQL'
do $$
declare v_room uuid;
begin
  insert into rooms (name) values ('Sala listini') returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'L1', 4);
end $$;
SQL
}

assert 500 "la riga inviata prende il prezzo del listino dell'ordine" "
begin;
$(prepara_tavolo)
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, is_default) values ('Sera', true) returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'L1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
  perform set_config('em18.sub', v_sub::text, true);
end \$\$;
select unit_price_cents from order_lines
 where submission_id = current_setting('em18.sub')::uuid;
rollback;"

assert 500 "cambiare il listino a meta' servizio non riprezza le righe gia' inviate" "
begin;
$(prepara_tavolo)
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, is_default) values ('Sera', true) returning id into v_list;
  insert into price_list_items (price_list_id, menu_item_id, price_cents)
    select v_list, id, 500 from menu_items where name = 'Margherita';
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid();
begin
  perform submit_order(v_sub, (select id from tables where name = 'L1'), 2,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Margherita'),
      'quantity', 1)));
  perform set_config('em18.sub', v_sub::text, true);
end \$\$;
reset role;
update price_list_items set price_cents = 9900;
select unit_price_cents from order_lines
 where submission_id = current_setting('em18.sub')::uuid;
rollback;"

assert t "un ordine delivery importato nasce sul listino delivery" "
begin;
do \$\$
declare v_list uuid;
begin
  insert into price_lists (name, channel) values ('Delivery', 'delivery') returning id into v_list;
  insert into external_menu_map (source, external_ref, menu_item_id)
    select 'prova', 'EXT-18', id from menu_items where name = 'Margherita';
  perform set_config('em18.list', v_list::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"role\":\"service_role\"}';
set local role service_role;
do \$\$
begin
  perform set_config('em18.order', import_external_order(
    'prova', 'REF-18', 'delivery', 1, 'Cliente',
    jsonb_build_array(jsonb_build_object('external_item_ref', 'EXT-18', 'quantity', 1)))::text,
    true);
end \$\$;
-- service_role non ha la select su orders (e non deve averla): si asserisce dopo
-- essere tornati proprietari, come fa gia' check_integrations_db.sh.
reset role;
select price_list_id = current_setting('em18.list')::uuid
  from orders where id = current_setting('em18.order')::uuid;
rollback;"

# 4. CAMBIO A MANO: E' UNA DECISIONE SUL DENARO --------------------------------
assert_sql_fails_with 42501 "senza prezzo_libero il listino non si cambia a mano" "
begin;
$(prepara_tavolo)
update staff set permissions = array[]::text[] where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

assert_sql_succeeds "con prezzo_libero il listino si cambia" "
begin;
$(prepara_tavolo)
update staff set permissions = array['prezzo_libero'] where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

# Uno staff disattivato non autorizza piu' niente, come per il prezzo libero.
assert_sql_fails_with 42501 "uno staff disattivato non cambia listino" "
begin;
$(prepara_tavolo)
update staff set permissions = array['prezzo_libero'], active = false where name = 'Mario';
insert into price_lists (name) values ('Prova');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
do \$\$
begin
  perform set_order_price_list(
    open_order((select id from tables where name = 'L1'), 2,
               (select id from staff where name = 'Mario')),
    (select id from price_lists where name = 'Prova'),
    (select id from staff where name = 'Mario'));
end \$\$;
rollback;"

# Il listino si scrive solo dalla RPC. Qui non serve nemmeno arrivare alla RLS:
# `authenticated` ha la update per COLONNA su orders (solo status e closed_at,
# dal 00003), quindi Postgres nega la tabella prima ancora di valutare la policy.
assert_sql_fails_with 42501 "il listino dell'ordine non si scrive con una update diretta" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
update orders set price_list_id = null;
rollback;"

assert_sql_fails "i listini non sono scrivibili da una postazione non admin" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
insert into price_lists (name) values ('Abusivo');
rollback;"

echo "LISTINI DB OK"
