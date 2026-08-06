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

echo "OK: 00026_giornata_fiscale"
