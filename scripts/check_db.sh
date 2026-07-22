#!/bin/bash
set -euo pipefail

# psql is not installed on this machine, so we can't connect directly to
# DB_URL like the brief's original script does. Instead, run every query
# through the Postgres container that `supabase start` launches.
#
# Il nome è ancorato al progetto: un filtro per sottostringa (name=supabase_db)
# pescherebbe un container a caso se gira anche un altro progetto Supabase.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione. Lancia 'supabase start' dalla root del progetto." >&2
  echo "       (altro progetto? override con SUPABASE_DB_CONTAINER=<nome> $0)" >&2
  exit 1
fi

db_query() {
  docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"
}

# Fallisce lo script sul primo valore inatteso, dicendo quale asserzione.
assert() {
  local expected="$1" label="$2" sql="$3"
  local actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2
    exit 1
  fi
}

# --- dati: migration + seed applicati ---------------------------------------
assert 4 "stations seeded"    "select count(*) from stations"
assert 3 "staff seeded"       "select count(*) from staff"
assert 6 "menu_items seeded"  "select count(*) from menu_items"
assert 4 "devices seeded"     "select count(*) from devices"
assert 1 "un solo registratore fiscale attivo" \
  "select count(*) from devices where kind='fiscal_register' and active"

# --- verify_pin: crypt() risolvibile dopo il ritorno di pgcrypto in extensions
assert t "verify_pin PIN corretto" "select verify_pin(id, '1111') from staff where name='Mario'"
assert f "verify_pin PIN errato"   "select verify_pin(id, '0000') from staff where name='Mario'"

# --- invarianti di sicurezza ------------------------------------------------
# Girano come postgres (superuser-ish: bypassa RLS e possiede le tabelle),
# quindi non provano l'accesso: interrogano il catalogo, che è ciò che conta.
assert f "anon NON esegue verify_pin" \
  "select has_function_privilege('anon','verify_pin(uuid,text)','execute')"
assert f "anon NON esegue set_sold_out" \
  "select has_function_privilege('anon','set_sold_out(uuid,boolean)','execute')"
assert f "authenticated NON legge staff.pin_hash" \
  "select has_column_privilege('authenticated','staff','pin_hash','select')"
assert t "RLS attiva sulle cinque tabelle" \
  "select bool_and(relrowsecurity) from pg_class
     where relnamespace='public'::regnamespace
       and relname in ('stations','staff','menu_categories','menu_items','devices')"

echo "DB OK"
