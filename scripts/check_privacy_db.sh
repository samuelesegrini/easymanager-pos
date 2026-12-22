#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness delle migrazioni 00049-00050: la versione minima dell'app, e i dati
# personali che si esportano, si cancellano e scadono.
source "$(dirname "$0")/db_assert.sh"

POSTAZIONE="00000000-0000-4000-8000-0000000000e7"
come() {
  cat <<SQL
set local "request.jwt.claims" = '{"sub":"$POSTAZIONE","app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}
fai() { printf 'do $f$ begin perform %s; end $f$;\n' "$1"; }
entra() { fai "verify_pin((select id from staff where name = '$1'), '$2')"; }
TITOLARE="$(come cassa) $(entra Titolare 9999)"
C="current_setting('em07.c')::uuid"

# Una cliente con punti, due prenotazioni passate (una presa prima della scheda,
# riconosciuta dal numero) e una venuta da un portale, e un altro cliente.
scena() {
  cat <<'SQL'
do $$
declare v_c uuid; v_altro uuid;
begin
  insert into customers (name, contact, card_code) values ('Giulia Prova', '+39 333 700 0007', 'T07') returning id into v_c;
  insert into customers (name, contact) values ('Altro Prova', '333 800 0008') returning id into v_altro;
  insert into loyalty_movements (customer_id, points, reason) values (v_c, 12, 'rettifica');
  insert into reservations (customer_name, phone, starts_at, ends_at, covers, note, customer_id, status) values
    ('Giulia', null, now() - interval '9 days', now() - interval '9 days' + interval '2 hours', 2, 'allergica', v_c, 'arrivata'),
    ('Luca', '3338000008', now() - interval '9 days', now() - interval '9 days' + interval '2 hours', 3, 'finestra', null, 'arrivata');
  alter table reservations disable trigger reservations_link_customer;
  insert into reservations (customer_name, phone, starts_at, ends_at, covers, status, external_source, external_ref) values
    ('Giulia P.', '3337000007', now() - interval '20 days', now() - interval '20 days' + interval '2 hours', 4, 'no_show', 'p07', 'r1');
  alter table reservations enable trigger reservations_link_customer;
  insert into webhook_events (source, external_id, kind, payload, import_request) values
    ('p07', 'evento-1', 'reservation.created', '{"nome":"Giulia P."}', '{"p_external_ref":"r1","p_name":"Giulia P."}'),
    ('p07', 'evento-2', 'reservation.created', '{"nome":"Luca"}', '{"p_external_ref":"r2"}');
  perform set_config('em07.c', v_c::text, true), set_config('em07.altro', v_altro::text, true);
end $$;
SQL
}
CANCELLA="$(fai "erase_customer($C)")"
DOPO="reset role;"

echo "-- versione minima (00049)"
assert "1" "una sola versione minima, leggibile dalla postazione" "
begin; $(come sala) select count(*) from app_requirements; rollback;"
assert_sql_fails_with 42501 "nessuna postazione la cambia" "
begin; $(come admin) update app_requirements set minimum_version = '9.9.9'; rollback;"
assert_sql_fails_with 23514 "un numero che non e' una versione non entra" "
begin; update app_requirements set minimum_version = '0.7'; rollback;"
# Un minimo sopra la versione dell'app avviserebbe anche chi e' aggiornato.
VERSIONE="$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\} *$/\1/p' project.yml | head -1)"
assert "t" "l'app di questo repository ($VERSIONE) basta al suo database" "
select string_to_array(minimum_version, '.')::int[] <= string_to_array('$VERSIONE', '.')::int[] from app_requirements;"

echo "-- esportazione (00050)"
assert "Giulia Prova:1:2" "l'esportazione ha scheda, punti e prenotazioni, anche quella presa dal numero" "
begin; $(scena) $TITOLARE
select (d->'cliente'->>'nome') || ':' || jsonb_array_length(d->'punti') || ':' || jsonb_array_length(d->'prenotazioni')
  from (select export_customer($C)::jsonb as d) x; rollback;"
assert "f" "l'esportazione non contiene i dati di un altro" "
begin; $(scena) $TITOLARE select export_customer($C) ~ 'Luca|8000008'; rollback;"
assert "1" "l'esportazione resta nel registro" "
begin; $(scena) $TITOLARE $(fai "export_customer($C)") $DOPO
select count(*) from action_log where action = 'cliente_esportato' and detail->>'cliente' = current_setting('em07.c'); rollback;"
for funzione in export_customer erase_customer; do
  assert_sql_fails_with 42501 "$funzione: serve il permesso di titolare" "
begin; $(scena) $(come cassa) $(entra Anna 2222) select $funzione($C); rollback;"
  assert_sql_fails_with 42501 "$funzione: serve un turno aperto" "
begin; $(scena) $(come admin) select $funzione($C); rollback;"
  assert_sql_fails_with 42501 "$funzione: non dalla sala" "
begin; $(scena) $(come sala) $(entra Titolare 9999) select $funzione($C); rollback;"
done

echo "-- cancellazione (00050)"
assert "Cliente cancellato::" "della scheda non resta niente" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO
select name || ':' || coalesce(contact, '') || ':' || coalesce(card_code, '') from customers where id = $C; rollback;"
assert "0" "nessuna schermata lo mostra piu'" "
begin; $(scena) $TITOLARE $CANCELLA
select (select count(*) from customers where id = $C) + (select count(*) from customer_points where customer_id = $C); rollback;"
assert "2:0" "le sue prenotazioni restano senza nome, telefono e note" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO
select count(*) filter (where customer_name = 'Dati cancellati' and phone is null and note is null) || ':' ||
       count(*) filter (where customer_name like 'Giulia%') from reservations; rollback;"
assert "Luca:finestra" "quelle di un altro non si toccano" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO
select customer_name || ':' || note from reservations where phone = '3338000008'; rollback;"
assert "{}:Luca" "si svuota l'evento del suo portale, e solo quello" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO
select (select payload::text from webhook_events where external_id = 'evento-1') || ':' ||
       (select payload->>'nome' from webhook_events where external_id = 'evento-2'); rollback;"
assert "12" "i movimenti dei punti restano" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO
select sum(points) from loyalty_movements where customer_id = $C; rollback;"
assert "2" "se il numero e' di due clienti, valgono solo le prenotazioni legate" "
begin; $(scena) insert into customers (name, contact) values ('Coniuge', '3337000007'); $TITOLARE $CANCELLA $DOPO
select count(*) from reservations where customer_name in ('Giulia P.', 'Dati cancellati')
   and (customer_name = 'Giulia P.') = (customer_id is null); rollback;"
assert_sql_fails_with 23503 "non si cancella due volte" "
begin; $(scena) $TITOLARE $CANCELLA $CANCELLA rollback;"

SOSPESO="insert into orders (table_id, covers, status, closed_at, settled_customer_id, cover_charge_cents)
  select id, 1, 'chiuso', now(), $C, 500 from tables limit 1;"
assert_sql_fails_with EMDEB "chi deve dei soldi non si cancella" "
begin; $(scena) $SOSPESO $TITOLARE $CANCELLA rollback;"
assert "1" "saldato il conto si cancella, e il conto resta" "
begin; $(scena) $SOSPESO
insert into payments (order_id, method, amount_cents) select id, 'contanti', 500 from orders where settled_customer_id = $C;
$TITOLARE $CANCELLA $DOPO select count(*) from orders where settled_customer_id = $C; rollback;"
assert_sql_fails_with 23503 "un debito non si intesta a un cliente cancellato" "
begin; $(scena) $TITOLARE $CANCELLA $DOPO $SOSPESO rollback;"
PRENOTA="insert into reservations (customer_name, phone, starts_at, ends_at, covers) values
  ('Giulia', '333 7000007', now() + interval '1 day', now() + interval '26 hours', 2);"
assert_sql_fails_with EMPRE "chi ha una prenotazione da onorare non si cancella" "
begin; $(scena) $PRENOTA $TITOLARE $CANCELLA rollback;"
assert "3" "disdetta la prenotazione si cancella" "
begin; $(scena) $PRENOTA update reservations set status = 'disdetta' where starts_at > now() and phone = '333 7000007';
$TITOLARE $CANCELLA $DOPO select count(*) from reservations where customer_name = 'Dati cancellati'; rollback;"
assert_sql_fails_with 42501 "una postazione non rende anonimo nessuno scavalcando i controlli" "
begin; $(scena) $(come cassa) update customers set anonymized_at = now(), contact = null, card_code = null where id = $C; rollback;"

echo "-- dati che scadono (00050)"
VECCHIE="update reservations set starts_at = starts_at - interval '13 months', ends_at = ends_at - interval '13 months' where phone = '3338000008';
update webhook_events set received_at = now() - interval '31 days' where external_id = 'evento-2';"
assert "1:1" "dopo dodici mesi una prenotazione perde i dati personali, le altre no" "
begin; $(scena) $VECCHIE $(fai "interno.pulisci_dati_personali()")
select count(*) filter (where customer_name = 'Dati cancellati') || ':' || count(*) filter (where customer_name = 'Giulia')
  from reservations; rollback;"
assert "{}:Giulia P." "dopo trenta giorni l'evento di un portale si svuota, gli altri no" "
begin; $(scena) $VECCHIE $(fai "interno.pulisci_dati_personali()")
select (select payload::text from webhook_events where external_id = 'evento-2') || ':' ||
       (select payload->>'nome' from webhook_events where external_id = 'evento-1'); rollback;"
assert "1" "la pulizia e' in programma ogni notte" "
select count(*) from cron.job where jobname = 'pulisci-dati-personali' and active;"

echo "PRIVACY DB OK"
