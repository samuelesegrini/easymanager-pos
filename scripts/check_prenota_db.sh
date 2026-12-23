#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00054: le regole delle prenotazioni e quello che un
# cliente può fare dalla pagina.
source "$(dirname "$0")/db_assert.sh"

come() {
  cat <<SQL
set local "request.jwt.claims" = '{"app_metadata":{"station_role":"$1"}}';
set local role authenticated;
SQL
}
fai() { printf 'do $f$ begin perform %s; end $f$;\n' "$1"; }

# Il giorno di prova: fra sette giorni, qualunque giorno sia oggi. Si cena
# dalle 19:30 alle 21:00; in due si resta 90 minuti, dal quinto coperto due ore.
GIORNO="((now() at time zone 'Europe/Rome')::date + 7)"
# Una scena da proprietario: regole salvate, capienza a 10 e agenda vuota quel giorno.
scena() {
  cat <<SQL
do \$s\$ begin
  delete from reservations where (starts_at at time zone 'Europe/Rome')::date = $GIORNO;
  update reservation_settings set max_covers = 10;
  perform set_config('request.jwt.claims', '{"app_metadata":{"station_role":"admin"}}', true);
  perform save_booking_rules(jsonb_build_object(
    'online_enabled', true, 'online_max_party', 8, 'online_max_covers', null,
    'online_notice_minutes', 120, 'online_days_ahead', 60, 'slot_minutes', 30,
    'venue_name', 'Trattoria Prova', 'venue_phone', '055 000000', 'venue_address', '',
    'hours', jsonb_build_array(jsonb_build_object('weekday', extract(isodow from $GIORNO),
      'first_seating', '19:30', 'last_seating', '21:00')),
    'durations', '[{"min_covers":1,"minutes":90},{"min_covers":5,"minutes":120}]'::jsonb,
    'closed_days', '[]'::jsonb) || coalesce(nullif('${1:-}', ''), '{}')::jsonb);
  perform set_config('request.jwt.claims', '', true);
end \$s\$;
SQL
}
alle() { echo "(($GIORNO + time '$1') at time zone 'Europe/Rome')"; }
chiave() { printf '%032x' "$1"; }
prenota() {  # chiave, ora, coperti, telefono, origine
  echo "web_booking_create('$(chiave "$1")', $(alle "$2"), $3, 'Rossi', '${4:-333 000 00$1$1}', null, '${5:-rete-$1}')"
}
LIBERI="select string_agg(o->>'time', ' ') from jsonb_array_elements(web_booking_slots($GIORNO, 2)) o where (o->>'available')::boolean"

# 1. LE REGOLE ---------------------------------------------------------------

assert "19:30|2|t" "le regole salvate si rileggono intere" "
begin; $(scena)
$(come cassa)
select (r->'hours'->0->>'first_seating') || '|' || jsonb_array_length(r->'durations') || '|' ||
       (case when (r->>'online_enabled')::boolean then 't' else 'f' end) from booking_rules() r;
rollback;"

assert_sql_fails_with 42501 "la cassa non cambia le regole" "
begin; $(come cassa)
select save_booking_rules('{}'); rollback;"
assert_sql_fails_with 42501 "la cucina non le legge" "
begin; $(come cucina)
select booking_rules(); rollback;"
assert_sql_fails_with EMWEB "senza telefono la pagina non si accende" "begin; $(scena '{"venue_phone":""}') rollback;"
assert_sql_fails_with EMWEB "senza orari la pagina non si accende" "begin; $(scena '{"hours":[]}') rollback;"
assert_sql_fails_with 23514 "la durata per uno ci vuole sempre" "
begin; $(scena '{"durations":[{"min_covers":2,"minutes":90}]}') rollback;"

# 2. GLI ORARI ---------------------------------------------------------------

assert "19:30 20:00 20:30 21:00" "gli orari vanno dal primo all'ultimo" "begin; $(scena) $LIBERI; rollback;"
assert "" "in un giorno di chiusura non si prenota" "
begin; $(scena) insert into closed_days values ($GIORNO); $LIBERI; rollback;"
assert "" "a pagina spenta non ci sono orari" "begin; $(scena '{"online_enabled":false}') $LIBERI; rollback;"
assert "0" "un gruppo troppo grande non ha orari" "
begin; $(scena) select jsonb_array_length(web_booking_slots($GIORNO, 9)); rollback;"
assert "0" "oltre i giorni prenotabili non ha orari" "
begin; $(scena '{"online_days_ahead":6}') select jsonb_array_length(web_booking_slots($GIORNO, 2)); rollback;"
assert "0" "il preavviso si rispetta" "
begin; $(scena '{"online_notice_minutes":10080}')
select count(*) from jsonb_array_elements(web_booking_slots($GIORNO, 2)) o
 where (o->>'starts_at')::timestamptz < now() + interval '7 days'; rollback;"

# In due si resta 90 minuti: chi arriva alle 21:00 trova il posto di chi era li'
# dalle 19:30.
assert "21:00" "una sala piena alle 19:30 si libera quando si alzano" "
begin; $(scena)
insert into reservations (customer_name, starts_at, ends_at, covers) values ('Piena', $(alle 19:30), $(alle 21:00), 10);
$LIBERI; rollback;"
assert "" "la durata e' quella del gruppo che prenota" "
begin; $(scena)
insert into reservations (customer_name, starts_at, ends_at, covers) values ('Dopo', $(alle 21:15), $(alle 23:00), 6);
select string_agg(o->>'time', ' ') from jsonb_array_elements(web_booking_slots($GIORNO, 5)) o where (o->>'available')::boolean;
rollback;"
assert "t" "senza capienza il limite sono i posti ai tavoli" "
begin; $(scena) update reservation_settings set max_covers = null;
insert into reservations (customer_name, starts_at, ends_at, covers)
  select 'Piena', $(alle 19:30), $(alle 23:30), sum(seats) - 1 from tables;
select ($LIBERI) is null; rollback;"
assert "f" "i coperti della pagina si contano a parte" "
begin; $(scena '{"online_max_covers":4}')
$(fai "$(prenota 1 20:00 3)")
select (o->>'available')::boolean from jsonb_array_elements(web_booking_slots($GIORNO, 2)) o where o->>'time' = '20:00';
rollback;"

# 3. PRENOTARE E DISDIRE -----------------------------------------------------

assert "confermata|web|90|t" "chi prenota trova la prenotazione in agenda, con la sua durata" "
begin; $(scena)
$(fai "$(prenota 1 20:00 2)")
select status || '|' || external_source || '|' || extract(epoch from ends_at - starts_at)::int / 60 || '|' ||
       (case when external_ref <> '$(chiave 1)' then 't' else 'f' end)
  from reservations_day join (select id, external_ref from reservations) r using (id)
 where customer_name = 'Rossi' and starts_at = $(alle 20:00); rollback;"
assert 1 "la stessa richiesta due volte prenota una volta" "
begin; $(scena)
$(fai "$(prenota 1 20:00 2)") $(fai "$(prenota 1 20:00 2)")
select count(*) from reservations where external_source = 'web' and starts_at = $(alle 20:00); rollback;"
assert_sql_fails_with EMCAP "oltre la capienza non si prenota" "
begin; $(scena)
$(fai "$(prenota 1 20:00 8)") select $(prenota 2 20:30 3); rollback;"
assert_sql_fails_with EMCAP "un orario inventato non si prenota" "
begin; $(scena) select $(prenota 1 20:10 2); rollback;"
assert_sql_fails_with 23514 "un telefono a meta' non basta" "
begin; $(scena) select $(prenota 1 20:00 2 333); rollback;"
assert_sql_fails_with 22023 "una chiave corta si rifiuta" "
begin; $(scena) select web_booking_create('abc', $(alle 20:00), 2, 'Rossi', '333 0000000', null, 'r'); rollback;"
assert_sql_fails_with EMLIM "tre prenotazioni vive per numero" "
begin; $(scena)
$(for i in 1 2 3; do fai "$(prenota $i 20:00 1 '333 1112223')"; done)
select $(prenota 4 20:00 1 '+39 333 1112223'); rollback;"
assert_sql_fails_with EMLIM "cinque prenotazioni all'ora dalla stessa rete" "
begin; $(scena)
$(for i in 1 2 3 4 5; do fai "$(prenota $i 20:00 1 '' stessa)"; done)
select $(prenota 6 20:00 1 '' stessa); rollback;"

assert "disdetta|false|19:30 20:00 20:30 21:00" "la disdetta libera i posti, e ripeterla non e' un errore" "
begin; $(scena)
$(fai "$(prenota 1 20:00 8)")
$(fai "$(prenota 2 21:00 2)")
$(fai "web_booking_cancel('$(chiave 1)')")
select (web_booking_cancel('$(chiave 1)')->>'status') || '|' || (web_booking_get('$(chiave 1)')->>'cancellable')
       || '|' || ($LIBERI); rollback;"
assert_sql_fails_with 23514 "chi e' gia' a tavola non disdice" "
begin; $(scena)
$(fai "$(prenota 1 20:00 2)")
update reservations set status = 'arrivata' where external_source = 'web' and starts_at = $(alle 20:00);
select web_booking_cancel('$(chiave 1)'); rollback;"
assert t "una chiave sconosciuta non dice niente" "
select web_booking_get('$(chiave 99)') is null and web_booking_cancel('$(chiave 99)') is null;"

# 4. CHI PUO' CHIAMARLE ------------------------------------------------------

assert 0 "solo il servizio chiama le funzioni della pagina" "
select count(*) from pg_proc p, unnest(array['anon', 'authenticated']) r
 where p.proname like 'web\\_booking\\_%' and has_function_privilege(r, p.oid, 'execute');"
assert 0 "le tabelle nuove non si leggono direttamente" "
select count(*) from unnest(array['service_hours','closed_days','stay_durations','web_booking_origins']) t,
  unnest(array['anon','authenticated']) r where has_table_privilege(r, 'public.' || t, 'select');"

echo "PRENOTA DB OK"
