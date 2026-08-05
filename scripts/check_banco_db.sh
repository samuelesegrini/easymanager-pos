#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00019_banco: la sala di banco, i suoi slot, e
# l'annullamento di un conto parcheggiato.
source "$(dirname "$0")/db_assert.sh"

assert t "una sala puo' dichiararsi banco" "
begin;
insert into rooms (name, is_counter) values ('Banco', true) returning is_counter;
rollback;"

assert f "una sala normale non lo e'" "
begin;
insert into rooms (name) values ('Sala prova') returning is_counter;
rollback;"

assert t "la vista dei tavoli dice se lo slot e' di banco" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1);
  perform set_config('em19.room', v_room::text, true);
end \$\$;
select is_counter from table_status where room_id = current_setting('em19.room')::uuid;
rollback;"

# Il banco non e' un caso speciale: un conto parcheggiato si apre, si riempie e
# si incassa dalle stesse funzioni di un tavolo qualunque.
assert 1 "uno slot di banco apre un conto come un tavolo qualunque" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform submit_order(gen_random_uuid(), current_setting('em19.table')::uuid, 1,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
end \$\$;
select count(*) from orders
 where table_id = current_setting('em19.table')::uuid and status = 'aperto';
rollback;"

assert 2 "piu' slot = piu' conti parcheggiati insieme" "
begin;
do \$\$
declare v_room uuid; v_b1 uuid; v_b2 uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_b1;
  insert into tables (room_id, name, seats) values (v_room, 'B2', 1) returning id into v_b2;
  perform set_config('em19.room', v_room::text, true);
  perform set_config('em19.b1', v_b1::text, true);
  perform set_config('em19.b2', v_b2::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform open_order(current_setting('em19.b1')::uuid, 1, null);
  perform open_order(current_setting('em19.b2')::uuid, 1, null);
end \$\$;
select count(*) from orders o
  join tables t on t.id = o.table_id
 where t.room_id = current_setting('em19.room')::uuid and o.status = 'aperto';
rollback;"

# La vendita rapida al banco si appoggia a questo: battute le righe su uno slot
# libero, `open_order` restituisce QUELL'ordine e non ne apre un secondo. Se
# aprisse un ordine nuovo, la cassa incasserebbe un conto vuoto e le righe
# resterebbero da un'altra parte.
assert t "dopo l'invio, aprire lo stesso slot ritrova lo stesso conto" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_sub uuid := gen_random_uuid(); v_dalle_righe uuid; v_riaperto uuid;
begin
  perform submit_order(v_sub, current_setting('em19.table')::uuid, 1,
    (select id from staff where name = 'Mario'),
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  select order_id into v_dalle_righe from order_lines where submission_id = v_sub limit 1;
  v_riaperto := open_order(current_setting('em19.table')::uuid, 1,
                           (select id from staff where name = 'Mario'));
  perform set_config('em19.uguali', (v_dalle_righe = v_riaperto)::text, true);
end \$\$;
select current_setting('em19.uguali')::boolean;
rollback;"

# «Svuotare uno scontrino»: il conto sbagliato si annulla, non si cancella.
assert annullato "un conto parcheggiato si annulla" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_order uuid;
begin
  v_order := open_order(current_setting('em19.table')::uuid, 1, null);
  perform cancel_order(v_order);
  perform set_config('em19.order', v_order::text, true);
end \$\$;
select status from orders where id = current_setting('em19.order')::uuid;
rollback;"

assert 0 "annullato lo slot risulta libero nella vista" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
begin
  perform cancel_order(open_order(current_setting('em19.table')::uuid, 1, null));
end \$\$;
select count(*) from table_status
 where table_id = current_setting('em19.table')::uuid and occupied;
rollback;"

# Un conto gia' incassato non si annulla: sarebbe la porta per far sparire soldi
# gia' battuti su un documento fiscale.
assert_sql_fails_with 23514 "un conto con incassi sopra non si annulla" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_order uuid;
begin
  perform submit_order(gen_random_uuid(), current_setting('em19.table')::uuid, 1, null,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', (select id from menu_items where name = 'Bruschetta'),
      'quantity', 1)));
  select id into v_order from orders
   where table_id = current_setting('em19.table')::uuid and status = 'aperto';
  perform record_payment(v_order, 'contanti', 100, null, null, null, null);
  perform cancel_order(v_order);
end \$\$;
rollback;"

assert_sql_fails_with 42501 "la cucina non annulla i conti" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cucina\"}}';
set local role authenticated;
select cancel_order(gen_random_uuid());
rollback;"

assert_sql_fails_with 23514 "un conto gia' chiuso non si annulla" "
begin;
do \$\$
declare v_room uuid; v_table uuid;
begin
  insert into rooms (name, is_counter) values ('Banco prova', true) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'B1', 1) returning id into v_table;
  perform set_config('em19.table', v_table::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$
declare v_order uuid;
begin
  v_order := open_order(current_setting('em19.table')::uuid, 1, null);
  perform cancel_order(v_order);
  perform cancel_order(v_order);
end \$\$;
rollback;"

# La colonna nuova di rooms nasce protetta dal guardiano fail-closed di 00015:
# senza ruolo admin non si tocca. Si riapre la policy dentro la transazione per
# provare che, se un domani la si riallargasse, il trigger resta la seconda
# linea di difesa.
assert_sql_fails_with 42501 "il flag banco non si cambia senza essere admin" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova banco') returning id into v_room;
  perform set_config('em19.room', v_room::text, true);
end \$\$;
create policy prova_sala_rooms on rooms for update to authenticated
  using (station_role() = 'sala') with check (station_role() = 'sala');
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
update rooms set is_counter = true where id = current_setting('em19.room')::uuid;
rollback;"

assert_sql_succeeds "l'admin il banco lo dichiara" "
begin;
do \$\$
declare v_room uuid;
begin
  insert into rooms (name) values ('Prova banco') returning id into v_room;
  perform set_config('em19.room', v_room::text, true);
end \$\$;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}';
set local role authenticated;
update rooms set is_counter = true where id = current_setting('em19.room')::uuid;
rollback;"

echo "BANCO DB OK"
