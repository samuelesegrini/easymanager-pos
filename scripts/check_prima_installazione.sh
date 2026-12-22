#!/bin/bash
# Prova la procedura di docs/produzione/prima-installazione.md dal database vuoto
# al primo iPad: migrazioni senza dati di prova, prima postazione, controllo.
#
# AZZERA IL DATABASE LOCALE, e alla fine lo lascia com'e' dopo `supabase start`.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${EM_AZZERA_LOCALE:-0}" != "1" ]; then
  echo "Questa prova azzera il database Supabase locale. Per lanciarla: EM_AZZERA_LOCALE=1 $0" >&2
  exit 1
fi
source "$(dirname "$0")/db_assert.sh"
# Fissati qui: questa prova non deve poter toccare un altro progetto.
export EM_DATABASE_URL="postgresql://postgres:postgres@127.0.0.1:54322/postgres"
export EM_SUPABASE_URL="http://127.0.0.1:54321"
EM_SUPABASE_ANON_KEY="$(supabase status -o env 2>/dev/null | sed -n 's/^ANON_KEY="\(.*\)"$/\1/p')"
export EM_SUPABASE_ANON_KEY

CARTELLA="$(mktemp -d)"
FUNZIONI=""
trap '[ -z "$FUNZIONI" ] || kill "$FUNZIONI" 2>/dev/null || true; rm -rf "$CARTELLA"' EXIT
azzera() {
  supabase db reset "$@" > "$CARTELLA/reset.log" 2>&1 || { cat "$CARTELLA/reset.log" >&2; exit 1; }
}
fallisce() {  # fallisce <etichetta> <comando…>
  local etichetta="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "FAIL: $etichetta" >&2; exit 1; fi
}
nuova() { ./scripts/nuova_postazione.sh "$@"; }

echo "-- progetto vuoto"
azzera --no-seed
# Senza --no-verify-jwt: chi puo' entrare senza token lo dice config.toml, come
# in produzione.
supabase functions serve > "$CARTELLA/funzioni.log" 2>&1 &
FUNZIONI=$!
for _ in $(seq 1 60); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' -m 5 -X POST -d '{}' \
    "$EM_SUPABASE_URL/functions/v1/delivery-webhook" || true)" = "401" ] && break
  sleep 1
done
fallisce "un progetto senza admin e' passato per pronto" ./scripts/check_produzione.sh

echo "-- la prima postazione"
fallisce "la prima postazione non era l'admin" nuova sala Sala sala@prova.local <<<"password-lunga"
fallisce "accettato un PIN di tre cifre" nuova admin Ufficio admin@prova.local \
  <<<$'Titolare vero\n123\npassword-lunga'
fallisce "accettata una password corta" nuova admin Ufficio admin@prova.local \
  <<<$'Titolare vero\n4826\ncorta'
assert 0 "un tentativo sbagliato non lascia niente" "select count(*) from auth.users"
# Apici e spazi: i nomi veri ne hanno, e una password anche.
PASSWORD="l'orto di \"casa\" \$1"
nuova admin "Ufficio dell'orto" Admin@Prova.local <<<"Titolare d'Orto"$'\n4826\n'"$PASSWORD"
fallisce "accettata due volte la stessa email" nuova admin Doppione admin@prova.local <<<"password-lunga"
nuova cucina "Cucina" cucina@prova.local cucina <<<"password-lunga"
assert 2 "le postazioni sono quelle create" "select count(*) from stations"

echo "-- controllo"
./scripts/check_produzione.sh

echo "-- il primo iPad"
TOKEN="$(jq -n --arg p "$PASSWORD" '{email: "admin@prova.local", password: $p}' \
  | curl -s -m 20 -X POST "$EM_SUPABASE_URL/auth/v1/token?grant_type=password" \
      -H "apikey: $EM_SUPABASE_ANON_KEY" -H "Content-Type: application/json" -d @- \
  | jq -r '.access_token // empty')"
[ -n "$TOKEN" ] || { echo "FAIL: l'admin non entra con la sua password" >&2; exit 1; }
api() {  # api <percorso> [corpo]
  curl -s -m 20 "$EM_SUPABASE_URL/$1" -H "apikey: $EM_SUPABASE_ANON_KEY" \
    -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" ${2:+-d "$2"}
}
PERSONA="$(api "rest/v1/staff?select=id,name" | jq -r '.[0].id')"
[ "$(api rest/v1/rpc/verify_pin "{\"p_staff_id\":\"$PERSONA\",\"p_pin\":\"4826\"}")" = "true" ] \
  || { echo "FAIL: il PIN del titolare non apre il turno" >&2; exit 1; }
[ -n "$(api functions/v1/crea-postazione \
  '{"name":"Sala","role":"sala","email":"sala@prova.local","password":"password-lunga"}' \
  | jq -r '.id // empty')" ] || { echo "FAIL: l'admin non crea una postazione" >&2; exit 1; }

echo "-- il progetto di prova per Apple"
fallisce "i dati di prova sono entrati in un progetto in uso" \
  ./scripts/prepara_prova.sh <<<"password-per-apple"
azzera --no-seed
./scripts/prepara_prova.sh <<<"password-per-apple"
entra() {  # entra <email> <password>, stampa il codice HTTP
  curl -s -o /dev/null -w '%{http_code}' -m 20 -X POST \
    "$EM_SUPABASE_URL/auth/v1/token?grant_type=password" -H "apikey: $EM_SUPABASE_ANON_KEY" \
    -H "Content-Type: application/json" -d "{\"email\":\"$1\",\"password\":\"$2\"}"
}
for postazione in admin cassa sala1 cucina; do
  [ "$(entra $postazione@dev.local password-per-apple)" = "200" ] \
    || { echo "FAIL: $postazione non entra nel progetto di prova" >&2; exit 1; }
done
[ "$(entra admin@dev.local dev-password)" = "400" ] \
  || { echo "FAIL: vale ancora la password scritta nel repository" >&2; exit 1; }
assert 0 "nessun dispositivo: un incasso di prova non cerca una cassa vera" "select count(*) from devices"
fallisce "un progetto di prova e' passato per produzione" ./scripts/check_produzione.sh

azzera
echo "PRIMA INSTALLAZIONE OK"
