#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness del Piano 17 (migrazione 00037): asporto al banco, capienza e
# cliente delle prenotazioni, mappatura e riprova degli eventi dei portali.
source "$(dirname "$0")/db_assert.sh"

come() {
  cat <<SQL
set local "request.jwt.claims" = '{"app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}

# Un conto aperto e vuoto su un tavolo di una sala con coperto a 2,00, e un
# listino d'asporto; da proprietario. L'ordine resta in em37.order, il listino
# in em37.list.
conto_vuoto() {
  cat <<'SQL'
do $$
declare v_room uuid; v_table uuid; v_order uuid; v_list uuid;
begin
  insert into rooms (name, cover_charge_cents) values ('Sala asporto', 200) returning id into v_room;
  insert into tables (room_id, name, seats) values (v_room, 'ASPORTO', 2) returning id into v_table;
  insert into price_lists (name, channel) values ('Asporto', 'asporto') returning id into v_list;
  insert into orders (table_id, channel, covers, status, cover_charge_cents)
    values (v_table, 'sala', 1, 'aperto', 200) returning id into v_order;
  perform set_config('em37.order', v_order::text, true);
  perform set_config('em37.list', v_list::text, true);
end $$;
SQL
}
ORDINE="current_setting('em37.order')::uuid"
LISTINO="current_setting('em37.list')::uuid"

fai() {
  printf 'do $f$ begin perform %s; end $f$;\n' "$1"
}

# 1. L'ASPORTO ---------------------------------------------------------------

assert "asporto|t|0" "l'asporto prende il listino d'asporto e toglie il coperto" "
begin;
$(conto_vuoto)
$(come cassa)
$(fai "set_order_channel($ORDINE, 'asporto')")
reset role;
select channel || '|' || (case when price_list_id = $LISTINO then 't' else 'f' end) || '|' || cover_charge_cents
  from orders where id = $ORDINE;
rollback;"

assert "sala|200" "tornando alla sala torna il coperto della sala" "
begin;
$(conto_vuoto)
$(come cassa)
$(fai "set_order_channel($ORDINE, 'asporto')")
$(fai "set_order_channel($ORDINE, 'sala')")
reset role;
select channel || '|' || cover_charge_cents from orders where id = $ORDINE;
rollback;"

assert_sql_fails_with 23514 "a conto battuto il canale non cambia" "
begin;
$(conto_vuoto)
do \$f\$ declare v_sub uuid; begin
  insert into order_submissions (id, order_id) values (gen_random_uuid(), $ORDINE) returning id into v_sub;
  insert into order_lines (submission_id, order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
  values (v_sub, $ORDINE, (select id from menu_items where name = 'Caffè'), 'x', 0, 'x', 1);
end \$f\$;
$(come cassa)
select set_order_channel($ORDINE, 'asporto');
rollback;"

assert_sql_fails_with 23514 "il delivery lo apre solo l'import" "
begin;
$(conto_vuoto)
$(come cassa)
select set_order_channel($ORDINE, 'delivery');
rollback;"

assert_sql_fails_with 42501 "la cucina non cambia canale" "
begin;
$(conto_vuoto)
$(come cucina)
select set_order_channel($ORDINE, 'asporto');
rollback;"

# 2. LA CAPIENZA -------------------------------------------------------------

# Sei coperti dalle 20 alle 22 del 10 marzo 2031, gia' in agenda.
agenda_piena() {
  cat <<'SQL'
insert into reservations (customer_name, starts_at, ends_at, covers, status)
values ('Rossi', '2031-03-10 20:00 Europe/Rome', '2031-03-10 22:00 Europe/Rome', 6, 'confermata');
SQL
}
prenota() {
  echo "select save_reservation(null, 'Bianchi', null, '2031-03-10 $1 Europe/Rome', '2031-03-10 $2 Europe/Rome', $3, null, null, null)"
}

assert t "senza capienza impostata non c'e' limite" "
begin;
$(agenda_piena)
$(come cassa)
select $(prenota 21:00 23:00 500 | sed 's/^select //') is not null;
rollback;"

assert_sql_fails_with EMCAP "oltre la capienza la prenotazione si rifiuta" "
begin;
update reservation_settings set max_covers = 10;
$(agenda_piena)
$(come cassa)
$(prenota 21:00 23:00 5);
rollback;"

assert t "fino alla capienza si prenota" "
begin;
update reservation_settings set max_covers = 10;
$(agenda_piena)
$(come cassa)
select $(prenota 21:00 23:00 4 | sed 's/^select //') is not null;
rollback;"

assert t "dopo che il tavolo se n'e' andato i posti tornano liberi" "
begin;
update reservation_settings set max_covers = 10;
$(agenda_piena)
$(come cassa)
select $(prenota 22:00 23:30 10 | sed 's/^select //') is not null;
rollback;"

assert t "modificare una prenotazione non la conta due volte" "
begin;
update reservation_settings set max_covers = 6;
$(agenda_piena)
$(come cassa)
select save_reservation((select id from reservations where customer_name = 'Rossi'), 'Rossi', null,
  '2031-03-10 20:30 Europe/Rome', '2031-03-10 22:00 Europe/Rome', 6, null, null, null) is not null;
rollback;"

assert t "un no-show non occupa posti" "
begin;
update reservation_settings set max_covers = 6;
$(agenda_piena)
update reservations set status = 'no_show' where customer_name = 'Rossi';
$(come cassa)
select $(prenota 20:00 22:00 6 | sed 's/^select //') is not null;
rollback;"

assert 8 "il picco conta chi e' presente insieme, non chi passa nella serata" "
begin;
$(agenda_piena)
insert into reservations (customer_name, starts_at, ends_at, covers, status)
values ('Verdi', '2031-03-10 21:00 Europe/Rome', '2031-03-10 23:00 Europe/Rome', 2, 'attesa'),
       ('Neri', '2031-03-10 22:30 Europe/Rome', '2031-03-10 23:30 Europe/Rome', 3, 'attesa');
select reservation_peak_covers('2031-03-10 19:00 Europe/Rome', '2031-03-10 23:59 Europe/Rome');
rollback;"

assert f "la sala non cambia la capienza" "
begin;
$(come sala)
update reservation_settings set max_covers = 1;
reset role;
select max_covers is not null from reservation_settings;
rollback;"

# 3. IL CLIENTE --------------------------------------------------------------

assert t "il telefono lega la prenotazione al cliente, comunque sia scritto" "
begin;
insert into customers (name, contact) values ('Giulia', '+39 333 123 4567');
$(come cassa)
$(fai "save_reservation(null, 'Giulia', '3331234567', '2031-03-11 20:00 Europe/Rome', '2031-03-11 21:00 Europe/Rome', 2, null, null, null)")
reset role;
select customer_id = (select id from customers where name = 'Giulia')
  from reservations where customer_name = 'Giulia';
rollback;"

assert t "due clienti con lo stesso numero: nessun legame" "
begin;
insert into customers (name, contact) values ('Giulia', '3331234567'), ('Giulio', '333 1234567');
insert into reservations (customer_name, phone, starts_at, ends_at, covers)
values ('G.', '+393331234567', '2031-03-11 20:00 Europe/Rome', '2031-03-11 21:00 Europe/Rome', 2);
select customer_id is null from reservations where customer_name = 'G.';
rollback;"

# 4. I PORTALI ---------------------------------------------------------------

# Un ordine Deliverect fallito su un piatto non mappato, con la richiesta
# d'import come la scrive la Edge Function.
evento_fallito() {
  cat <<'SQL'
insert into webhook_events (source, external_id, kind, payload, processed_at, error, import_request)
values ('deliverect', 'EM37-1', 'order.created', '{}'::jsonb, now(),
        'piatto esterno non mappato: SKU-EM37',
        jsonb_build_object('p_source', 'deliverect', 'p_external_ref', 'EM37-1',
          'p_channel', 'delivery', 'p_covers', 1, 'p_customer_name', 'Cliente',
          'p_lines', jsonb_build_array(jsonb_build_object(
            'external_item_ref', 'SKU-EM37', 'external_item_name', 'Pizza del portale',
            'quantity', 2))));
SQL
}
EVENTO="(select id from webhook_events where external_id = 'EM37-1')"

assert "SKU-EM37|Pizza del portale|1" "il piatto che ha fatto fallire l'ordine e' da mappare" "
begin;
$(evento_fallito)
$(come admin)
select external_ref || '|' || external_name || '|' || eventi from external_items_to_map
 where source = 'deliverect' and external_ref = 'SKU-EM37';
rollback;"

assert "1|piatto esterno non mappato: SKU-EM37" "riprovare senza mappa fallisce, e resta scritto" "
begin;
$(evento_fallito)
$(come admin)
$(fai "retry_webhook_event($EVENTO)")
select attempts || '|' || error from webhook_events where id = $EVENTO;
rollback;"

assert false "e la riprova lo dice" "
begin;
$(evento_fallito)
$(come admin)
select retry_webhook_event($EVENTO)->>'ok';
rollback;"

assert "true|2|0" "mappato il piatto, l'ordine entra e l'evento torna pulito" "
begin;
$(evento_fallito)
$(come admin)
insert into external_menu_map (source, external_ref, menu_item_id)
  values ('deliverect', 'SKU-EM37', (select id from menu_items where name = 'Margherita'));
do \$f\$ begin
  perform set_config('em37.esito', retry_webhook_event($EVENTO)::text, true);
end \$f\$;
select (current_setting('em37.esito')::jsonb->>'ok') || '|' ||
       (select sum(quantity) from order_lines
         where order_id = (current_setting('em37.esito')::jsonb->>'id')::uuid) || '|' ||
       (select count(*) from external_items_to_map where external_ref = 'SKU-EM37');
rollback;"

assert t "riprovare due volte non crea due ordini" "
begin;
$(evento_fallito)
insert into external_menu_map (source, external_ref, menu_item_id)
  values ('deliverect', 'SKU-EM37', (select id from menu_items where name = 'Margherita'));
$(come admin)
select (select retry_webhook_event($EVENTO)->>'id') = (select retry_webhook_event($EVENTO)->>'id');
rollback;"

assert_sql_fails_with 42501 "la cassa non riprova gli eventi" "
begin;
$(evento_fallito)
$(come cassa)
select retry_webhook_event($EVENTO);
rollback;"

assert_sql_fails_with 23514 "un evento senza richiesta registrata va reinviato dal portale" "
begin;
insert into webhook_events (source, external_id, kind, payload, error)
  values ('deliverect', 'EM37-OLD', 'order.created', '{}'::jsonb, 'vecchio');
$(come admin)
select retry_webhook_event((select id from webhook_events where external_id = 'EM37-OLD'));
rollback;"

assert_sql_fails_with 42501 "l'import resta del solo servizio" "
begin;
$(come admin)
select import_external_order('deliverect', 'X', 'delivery', 1, null, '[]'::jsonb);
rollback;"

assert f "anon non riprova eventi" \
  "select has_function_privilege('anon','retry_webhook_event(uuid)','execute')"
assert f "anon non legge la capienza" \
  "select has_table_privilege('anon','reservation_settings','select')"
assert f "anon non vede i piatti da mappare" \
  "select has_table_privilege('anon','external_items_to_map','select')"

echo "OK: rifiniture del Piano 17"
