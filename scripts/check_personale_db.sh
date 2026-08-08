#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Harness della migrazione 00029_personale: assumere, cambiare un PIN, e il
# confine che dice che l'hash non arriva da un client.
source "$(dirname "$0")/db_assert.sh"

admin() { echo "set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"admin\"}}'; set local role authenticated;"; }

# 1. IL CONFINE: L'HASH NON SI SCRIVE DA FUORI -------------------------------
# E' la parte che vale: un hash di password non deve poter arrivare da un
# client, o il PIN viene deciso dove non si controlla com'e' fatto.

assert f "authenticated non fa update su pin_hash" \
  "select has_column_privilege('authenticated','staff','pin_hash','update')"
assert f "authenticated non inserisce persone a mano" \
  "select has_table_privilege('authenticated','staff','insert')"
assert t "...ma cambia nome, permessi e stato" \
  "select has_column_privilege('authenticated','staff','name','update')
      and has_column_privilege('authenticated','staff','permissions','update')
      and has_column_privilege('authenticated','staff','active','update')"
assert f "e non legge l'hash, come prima" \
  "select has_column_privilege('authenticated','staff','pin_hash','select')"

# 2. ASSUMERE ----------------------------------------------------------------

assert t "l'admin assume, e il PIN funziona subito" "
begin;
$(admin)
do \$\$
begin
  perform set_config('em29.tizio',
    create_staff('Assunto test', '4321', '{cameriere}')::text, true);
end \$\$;
select verify_pin(current_setting('em29.tizio')::uuid, '4321');
rollback;"

assert f "...e un PIN sbagliato no" "
begin;
$(admin)
do \$\$
begin
  perform set_config('em29.tizio', create_staff('Assunto test', '4321')::text, true);
end \$\$;
select verify_pin(current_setting('em29.tizio')::uuid, '1234');
rollback;"

assert_sql_fails_with 42501 "la cassa non assume" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"cassa\"}}';
set local role authenticated;
select create_staff('Intruso', '4321');
rollback;"

assert_sql_fails_with 23514 "un PIN di tre cifre viene rifiutato" "
begin;
$(admin)
select create_staff('Corto', '123');
rollback;"

assert_sql_fails_with 23514 "un PIN con lettere viene rifiutato: il tastierino non le digita" "
begin;
$(admin)
select create_staff('Lettere', 'abcd');
rollback;"

assert_sql_fails_with 23502 "una persona senza nome non si assume" "
begin;
$(admin)
select create_staff('   ', '4321');
rollback;"

# 3. CAMBIARE IL PIN ---------------------------------------------------------

assert t "l'admin cambia il PIN, e vale il nuovo" "
begin;
$(admin)
do \$\$
declare v_id uuid;
begin
  v_id := create_staff('Cambio test', '1111');
  perform set_pin(v_id, '2222');
  perform set_config('em29.tizio', v_id::text, true);
end \$\$;
select verify_pin(current_setting('em29.tizio')::uuid, '2222')
   and not verify_pin(current_setting('em29.tizio')::uuid, '1111');
rollback;"

assert_sql_fails_with 42501 "la sala non cambia i PIN" "
begin;
set local \"request.jwt.claims\" = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
set local role authenticated;
select set_pin((select id from staff limit 1), '4321');
rollback;"

assert_sql_fails_with 23503 "cambiare il PIN a chi non esiste e' un errore, non un no-op" "
begin;
$(admin)
select set_pin(gen_random_uuid(), '4321');
rollback;"

# 4. CHI NON E' PIU' IN FORZA ------------------------------------------------
# Non si cancella: comande, pagamenti e movimenti lo citano, e lo storico non
# si riscrive.

assert f "disattivare toglie la persona dalle scelte" "
begin;
$(admin)
do \$\$
declare v_id uuid;
begin
  v_id := create_staff('Uscito test', '4321');
  update staff set active = false where id = v_id;
  perform set_config('em29.tizio', v_id::text, true);
end \$\$;
select active from staff where id = current_setting('em29.tizio')::uuid;
rollback;"

# Il PIN di chi non lavora piu' non apre piu' niente: verify_pin filtra su
# `active`, e non e' un dettaglio — e' la differenza fra licenziare qualcuno e
# lasciargli le chiavi.
assert f "...e il suo PIN non apre piu' nulla" "
begin;
$(admin)
do \$\$
declare v_id uuid;
begin
  v_id := create_staff('Uscito test', '4321');
  update staff set active = false where id = v_id;
  perform set_config('em29.tizio', v_id::text, true);
end \$\$;
select verify_pin(current_setting('em29.tizio')::uuid, '4321');
rollback;"

# 5. IL PIN NON VA IN QUERYSTRING --------------------------------------------
# Da psql request.method e' NULL, quindi la guardia non scatta qui: si asserisce
# che ci sia, leggendo il sorgente della funzione.

assert t "set_pin rifiuta le GET, come verify_pin" \
  "select prosrc like '%richiede POST%' from pg_proc where proname = 'set_pin'"
assert t "create_staff pure" \
  "select prosrc like '%richiede POST%' from pg_proc where proname = 'create_staff'"

echo "OK: 00029_personale"
