#!/bin/bash
# Crea l'accesso di un iPad: l'utente con cui entra e la sua postazione.
#
#   ./scripts/nuova_postazione.sh <admin|cassa|sala|cucina> <nome> <email> [reparto]
#
# Serve EM_DATABASE_URL (Connect > Session pooler). La password si digita quando
# la chiede, e si riscrive una volta sola sull'iPad.
#
# La prima postazione di un progetto vuoto e' l'admin, e con lei nasce il
# titolare: senza una persona con il PIN l'iPad si fermerebbe al tastierino.
#
# Fa le stesse verifiche della funzione `crea-postazione`, che pero' vuole gia'
# un admin per essere chiamata.
set -euo pipefail
cd "$(dirname "$0")/.."

errore() { echo "ERRORE: $1" >&2; exit 1; }
export EM_RUOLO="${1:?uso: nuova_postazione.sh <admin|cassa|sala|cucina> <nome> <email> [reparto]}"
export EM_NOME="${2:?manca il nome della postazione}"
export EM_EMAIL="$(printf '%s' "${3:?manca la email della postazione}" | tr '[:upper:]' '[:lower:]')"
export EM_REPARTO="${4:-}"
source scripts/pg.sh

case "$EM_RUOLO" in admin|cassa|sala|cucina) ;; *) errore "ruolo non valido: $EM_RUOLO" ;; esac
[[ "$EM_EMAIL" == ?*@?*.?* ]] || errore "email non valida: $EM_EMAIL"
# Il Kitchen Display filtra sul reparto: senza, non arriverebbe nessuna comanda.
[ "$EM_RUOLO" != "cucina" ] || [ -n "$EM_REPARTO" ] || errore "una postazione di cucina vuole un reparto"

PERSONE="$(pg_query "select count(*) from public.staff")"
export EM_TITOLARE="" EM_PIN=""
if [ "$PERSONE" = "0" ]; then
  [ "$EM_RUOLO" = "admin" ] || errore "la prima postazione deve essere l'admin"
  read -rp "Nome del titolare: " EM_TITOLARE
  [ -n "$EM_TITOLARE" ] || errore "il nome del titolare e' obbligatorio"
  read -rsp "PIN del titolare (quattro cifre): " EM_PIN; echo
  [[ "$EM_PIN" =~ ^[0-9]{4}$ ]] || errore "il PIN e' di quattro cifre"
fi
read -rsp "Password della postazione (almeno 12 caratteri): " EM_PASSWORD; echo
export EM_PASSWORD
[ "${#EM_PASSWORD}" -ge 12 ] || errore "la password e' almeno dodici caratteri"

# I valori arrivano a psql dall'ambiente e non dalla riga di comando, dove si
# leggerebbero nell'elenco dei processi. `:'nome'` li mette fra apici da se'.
#
# I campi di testo di auth.users non hanno un default: lasciati a NULL, il login
# fallisce (vedi supabase/seed.sql).
docker run --rm -i --add-host host.docker.internal:host-gateway \
  -e EM_PG_URL -e EM_RUOLO -e EM_NOME -e EM_EMAIL -e EM_REPARTO \
  -e EM_TITOLARE -e EM_PIN -e EM_PASSWORD "$PG_IMAGE" \
  sh -c 'psql "$EM_PG_URL" -X -q -v ON_ERROR_STOP=1' <<'SQL' >/dev/null || errore "postazione non creata, il database e' come prima"
\getenv ruolo EM_RUOLO
\getenv nome EM_NOME
\getenv email EM_EMAIL
\getenv reparto EM_REPARTO
\getenv titolare EM_TITOLARE
\getenv pin EM_PIN
\getenv password EM_PASSWORD
begin;
set local search_path = public, extensions;
insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token, email_change_token_new, email_change,
  created_at, updated_at)
values (gen_random_uuid(), '00000000-0000-0000-0000-000000000000', 'authenticated',
  'authenticated', :'email', crypt(:'password', gen_salt('bf', 10)), now(),
  jsonb_build_object('provider', 'email', 'providers', jsonb_build_array('email'),
                     'station_role', :'ruolo'),
  '{}', '', '', '', '', now(), now())
returning id as utente \gset
insert into auth.identities (provider_id, user_id, identity_data, provider,
  last_sign_in_at, created_at, updated_at)
values (:'utente', :'utente',
  jsonb_build_object('sub', :'utente', 'email', :'email', 'email_verified', true),
  'email', now(), now(), now());
insert into stations (name, role, department, auth_user_id)
values (:'nome', :'ruolo', nullif(:'reparto', ''), :'utente');
insert into staff (name, pin_hash, permissions)
select :'titolare', crypt(:'pin', gen_salt('bf')), '{titolare,cassiere,cameriere,prezzo_libero}'
 where :'titolare' <> '';
commit;
SQL
echo "Postazione «$EM_NOME» pronta: sull'iPad si entra con $EM_EMAIL."
