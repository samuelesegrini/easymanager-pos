#!/bin/bash
# Riempie un progetto Supabase vuoto con i dati finti di supabase/seed.sql: e'
# l'ambiente di prova, quello in cui entra la revisione di Apple.
#
#   EM_DATABASE_URL=<progetto di prova> ./scripts/prepara_prova.sh
#
# MAI sul progetto del locale: se trova dei dati si rifiuta.
#
# Cambia la password delle postazioni, che nel seed e' pubblica come questo
# repository, e toglie i dispositivi: i loro indirizzi sono di una rete vera, e
# un incasso di prova potrebbe trovarci la cassa fiscale di qualcuno.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/pg.sh
errore() { echo "ERRORE: $1" >&2; exit 1; }

[ "$(ultima_migrazione)" = "$(ls supabase/migrations | tail -1 | cut -d_ -f1)" ] \
  || errore "il progetto non e' all'ultima migrazione: prima supabase db push"
PIENO="$(pg_query "select (select count(*) from auth.users) + (select count(*) from public.staff)
  + (select count(*) from public.orders) + (select count(*) from public.customers)")"
[ "$PIENO" = "0" ] || errore "questo progetto contiene gia' dei dati"

read -rsp "Password delle postazioni di prova (almeno 12 caratteri): " EM_PASSWORD; echo
export EM_PASSWORD
[ "${#EM_PASSWORD}" -ge 12 ] || errore "la password e' almeno dodici caratteri"

{
  echo "\\getenv password EM_PASSWORD"
  echo "begin; set local search_path = public, extensions;"
  cat supabase/seed.sql
  echo "delete from devices;"
  echo "update auth.users set encrypted_password = crypt(:'password', gen_salt('bf', 10));"
  echo "commit;"
} | docker run --rm -i --add-host host.docker.internal:host-gateway \
  -e EM_PG_URL -e EM_PASSWORD "$PG_IMAGE" \
  sh -c 'psql "$EM_PG_URL" -X -q -v ON_ERROR_STOP=1' >/dev/null \
  || errore "dati non caricati, il progetto e' ancora vuoto"
echo "Progetto di prova pronto: admin@dev.local, cassa@dev.local, sala1@dev.local, cucina@dev.local."
