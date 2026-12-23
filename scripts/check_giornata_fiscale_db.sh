#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00026_giornata_fiscale: la giornata fiscale e' quella
# di Roma anche quando la sessione e' in UTC.
source "$(dirname "$0")/db_assert.sh"

# 1. LA FUNZIONE DICE ROMA, NON LA SESSIONE ------------------------------------
# Il caso che il bug ha mostrato: sessione UTC, ora di Roma gia' al giorno dopo.
# Con un istante fisso invece di now(), cosi' l'asserzione vale a ogni ora.

assert t "a mezzanotte e mezza di Roma la giornata fiscale e' gia' il giorno dopo" "
select ('2026-08-06 22:30:00+00'::timestamptz at time zone 'Europe/Rome')::date
     = '2026-08-07'::date"

assert t "...mentre current_date in sessione UTC direbbe ancora il 6" "
begin;
set local timezone = 'UTC';
select ('2026-08-06 22:30:00+00'::timestamptz)::date = '2026-08-06'::date;
rollback;"

assert t "la funzione non dipende dal fuso della sessione" "
begin;
set local timezone = 'America/New_York';
select giornata_fiscale() = (now() at time zone 'Europe/Rome')::date;
rollback;"

# 2. IL DEFAULT DELLA COLONNA E' QUELLO ----------------------------------------

assert t "doc_date nasce dalla giornata fiscale, non da current_date" "
select column_default like '%giornata_fiscale%'
  from information_schema.columns
 where table_name = 'fiscal_documents' and column_name = 'doc_date'"

assert t "un documento emesso ora porta la giornata fiscale di Roma" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
do \$\$ begin
  perform set_config('em26.doc',
    record_fiscal_document('scontrino', null, null, 'TEST-0001', 1000,
                           'sconosciuto', null, null, null)::text, true);
end \$\$;
select doc_date = (now() at time zone 'Europe/Rome')::date
  from fiscal_documents where id = current_setting('em26.doc')::uuid;
rollback;"

# 3. IL CONFINE ----------------------------------------------------------------

assert f "giornata_fiscale non e' eseguibile da anon" \
  "select has_function_privilege('anon','giornata_fiscale()','execute')"
assert t "authenticated puo' chiamarla" \
  "select has_function_privilege('authenticated','giornata_fiscale()','execute')"

# 4. LE CHIUSURE (00053) ---------------------------------------------------------
# L'esito dell'invio va sui documenti che la chiusura ha portato via: ne' su
# quelli battuti dopo, ne' su quelli di un'altra chiusura.

CASSA="set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';"
C1="'00000053-0000-0000-0000-000000000001'"
C2="'00000053-0000-0000-0000-000000000002'"
# doc <numero> <tipo> <quando>: un documento battuto a un'ora scelta.
doc() { echo "insert into fiscal_documents (kind, doc_number, total_cents, created_at) values ('$2', '$1', 100, $3);"; }
FA5="now() - interval '5 minutes'"

assert "2|ok|sconosciuto" "l'esito va sui documenti chiusi, non su quelli battuti dopo" "
begin; delete from fiscal_documents; $CASSA
$(doc A scontrino "$FA5") $(doc B scontrino "$FA5")
do \$\$ begin perform record_fiscal_closing($C1); end \$\$;
$(doc C scontrino "now() + interval '1 second'")
do \$\$ begin perform set_config('em53.n', set_transmission_status($C1, 'ok', 'esito 0', '<x/>')::text, true); end \$\$;
select current_setting('em53.n'), (select string_agg(distinct transmission_status, ',') from fiscal_documents where doc_number in ('A','B')),
       (select transmission_status from fiscal_documents where doc_number = 'C');
rollback;"

assert "errore|ok" "la chiusura di ieri e quella di oggi tengono ognuna il suo esito" "
begin; delete from fiscal_documents; $CASSA
$(doc A scontrino "now() - interval '3 hours'") $(doc B scontrino "$FA5")
do \$\$ begin
  perform record_fiscal_closing($C1, 7200);
  perform record_fiscal_closing($C2);
  perform set_transmission_status($C1, 'errore', null, null);
  perform set_transmission_status($C2, 'ok', null, null);
end \$\$;
select (select transmission_status from fiscal_documents where doc_number = 'A'),
       (select transmission_status from fiscal_documents where doc_number = 'B');
rollback;"

assert "1|1|1" "ripetere la stessa registrazione resta una chiusura sola, una riga nel registro" "
begin; delete from fiscal_documents; $CASSA $(doc A scontrino "$FA5")
do \$\$ begin perform record_fiscal_closing($C1); perform set_config('em53.n', record_fiscal_closing($C1)::text, true); end \$\$;
select current_setting('em53.n'), (select count(*) from fiscal_closings where id = $C1),
       (select count(*) from action_log where action = 'chiusura_fiscale' and detail->>'chiusura' = $C1);
rollback;"

assert 1 "preconti, vendite in emergenza e documenti di giorni prima restano fuori" "
begin; delete from fiscal_documents; $CASSA
$(doc A scontrino "$FA5") $(doc B preconto "$FA5") 
with o as (insert into orders (channel, covers, status) values ('asporto', 1, 'chiuso') returning id)
insert into fiscal_documents (kind, order_id, transmission_detail, vat_breakdown, total_cents, created_at) select 'emergenza', id, 'RT spenta', '[]', 100, $FA5 from o;
 $(doc D scontrino "now() - interval '30 hours'")
select record_fiscal_closing($C1);
rollback;"

assert "0|0" "annotare dal pannello una giornata gia' annotata non fa una chiusura vuota" "
begin; delete from fiscal_documents; $CASSA $(doc A scontrino "$FA5")
do \$\$ begin perform record_fiscal_closing($C1); perform set_config('em53.n', record_fiscal_closing($C2, 0, true)::text, true); end \$\$;
select current_setting('em53.n'), (select count(*) from fiscal_closings where id = $C2);
rollback;"

assert "<scontrino/>|<x/>" "la risposta della verifica non copre quella dello scontrino" "
begin; delete from fiscal_documents; $CASSA $(doc A scontrino "$FA5")
update fiscal_documents set raw_response = '<scontrino/>';
do \$\$ begin perform record_fiscal_closing($C1); perform set_transmission_status($C1, 'ok', null, '<x/>'); end \$\$;
select (select raw_response from fiscal_documents), (select raw_response from fiscal_closings where id = $C1);
rollback;"

SALA="set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}'; set local role authenticated;"
assert_sql_fails_with 42501 "la sala non registra chiusure" "begin; $SALA select record_fiscal_closing($C1); rollback;"
assert_sql_fails_with 42501 "la sala non scrive gli esiti" "begin; $SALA select set_transmission_status($C1, 'ok', null, null); rollback;"
assert_sql_fails_with 23514 "un esito senza la sua chiusura viene rifiutato" "
begin; $CASSA set local role authenticated; select set_transmission_status($C1, 'ok', null, null); rollback;"
assert_sql_fails_with 42501 "una chiusura non si scrive con una insert diretta" "
begin; $CASSA set local role authenticated; insert into fiscal_closings (id, closed_at) values ($C1, now()); rollback;"
assert f "le chiusure non si registrano da anon" \
  "select has_function_privilege('anon','record_fiscal_closing(uuid,int,boolean)','execute')"

echo "OK: giornata fiscale e chiusure"
