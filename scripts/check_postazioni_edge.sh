#!/bin/bash
# Prova la Edge Function `crea-postazione` davvero: la serve in locale e ci
# spara contro le richieste che deve accettare e quelle che deve rifiutare.
#
# Il pezzo che conta è il controllo di chi chiama. Questa funzione **crea
# credenziali**: un endpoint che le crea senza guardare chi chiede è una porta
# aperta con scritto «entrate», e il fatto che l'app lo chiami solo dalla
# schermata giusta non è una difesa — chiunque abbia l'URL può chiamarlo a mano.
set -euo pipefail
cd "$(dirname "$0")/.."

CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
PORT=54321
ANON="eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

supabase functions serve --no-verify-jwt >/tmp/postazioni-serve.log 2>&1 &
SERVE_PID=$!
trap 'kill $SERVE_PID 2>/dev/null || true' EXIT

# Pronta = la funzione risponde 401, il suo «serve un token». Un codice qualunque
# non basta: mentre il runtime si alza il gateway risponde gia', con un 503.
code=000
for _ in $(seq 1 60); do
  code=$(curl -s -o /dev/null -w "%{http_code}" -m 5 \
    "http://127.0.0.1:${PORT}/functions/v1/crea-postazione" -X POST -d '{}' || true)
  [ "$code" = "401" ] && break
  sleep 1
done
if [ "$code" != "401" ]; then
  echo "FAIL: le funzioni non rispondono (HTTP $code)" >&2; cat /tmp/postazioni-serve.log >&2; exit 1
fi

# Il token di una postazione: si chiede a GoTrue come farebbe l'app.
token_di() {
  curl -s -X POST "http://127.0.0.1:${PORT}/auth/v1/token?grant_type=password" \
    -H "apikey: $ANON" -H "Content-Type: application/json" \
    -d "{\"email\":\"$1\",\"password\":\"dev-password\"}" \
    | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p'
}

chiama() {
  local token="$1" corpo="$2"
  local args=(-s -o /dev/null -w "%{http_code}" -m 20 -X POST
              "http://127.0.0.1:${PORT}/functions/v1/crea-postazione"
              -H "apikey: $ANON" -H "Content-Type: application/json" -d "$corpo")
  [ -n "$token" ] && args+=(-H "Authorization: Bearer $token")
  curl "${args[@]}"
}

atteso() {
  local codice="$1" etichetta="$2" token="$3" corpo="$4" ottenuto
  ottenuto="$(chiama "$token" "$corpo")"
  if [ "$ottenuto" != "$codice" ]; then
    echo "FAIL: $etichetta -- atteso HTTP $codice, ottenuto $ottenuto" >&2
    exit 1
  fi
}

ADMIN="$(token_di admin@dev.local)"
CASSA="$(token_di cassa@dev.local)"
[ -n "$ADMIN" ] || { echo "FAIL: nessun token per admin@dev.local" >&2; exit 1; }
[ -n "$CASSA" ] || { echo "FAIL: nessun token per cassa@dev.local" >&2; exit 1; }

# 1. IL CONFINE --------------------------------------------------------------

atteso 401 "senza token non si crea niente" "" \
  '{"name":"X","role":"sala","email":"x1@dev.local","password":"password-lunga"}'

atteso 403 "la cassa non crea postazioni" "$CASSA" \
  '{"name":"X","role":"sala","email":"x2@dev.local","password":"password-lunga"}'

atteso 401 "un token inventato non passa" "non-e-un-token" \
  '{"name":"X","role":"sala","email":"x3@dev.local","password":"password-lunga"}'

# 2. I CONTROLLI SUL CORPO ---------------------------------------------------

atteso 400 "un ruolo fuori elenco viene rifiutato" "$ADMIN" \
  '{"name":"X","role":"padrone","email":"x4@dev.local","password":"password-lunga"}'

atteso 400 "una password corta viene rifiutata" "$ADMIN" \
  '{"name":"X","role":"sala","email":"x5@dev.local","password":"corta"}'

atteso 400 "un'email storta viene rifiutata" "$ADMIN" \
  '{"name":"X","role":"sala","email":"nonunemail","password":"password-lunga"}'

atteso 400 "il nome della postazione e' obbligatorio" "$ADMIN" \
  '{"name":"  ","role":"sala","email":"x6@dev.local","password":"password-lunga"}'

# Una cucina senza reparto non riceverebbe nessuna comanda: il Kitchen Display
# filtra su quello. Meglio dirlo adesso che scoprirlo a servizio iniziato.
atteso 400 "una cucina senza reparto viene rifiutata" "$ADMIN" \
  '{"name":"KDS","role":"cucina","email":"x7@dev.local","password":"password-lunga"}'

# 3. IL CASO BUONO -----------------------------------------------------------

NUOVA="postazione-$RANDOM@dev.local"
atteso 201 "l'admin crea una postazione" "$ADMIN" \
  "{\"name\":\"Sala 2\",\"role\":\"sala\",\"email\":\"$NUOVA\",\"password\":\"password-lunga\"}"

db_query() { docker exec -i "$CONTAINER" psql -qtAc "$1" -U postgres -d postgres; }

# Il ruolo deve stare nel METADATO, non solo nella tabella: e' di li' che
# station_role() lo legge, ed e' su quello che poggia ogni policy RLS.
ruolo="$(db_query "select raw_app_meta_data->>'station_role' from auth.users where email = '$NUOVA'")"
if [ "$ruolo" != "sala" ]; then
  echo "FAIL: station_role nel metadato -- atteso 'sala', ottenuto '$ruolo'" >&2; exit 1
fi

legata="$(db_query "select count(*) from stations s join auth.users u on u.id = s.auth_user_id where u.email = '$NUOVA'")"
if [ "$legata" != "1" ]; then
  echo "FAIL: la postazione non e' legata al suo utente" >&2; exit 1
fi

# 4. NIENTE UTENTI ORFANI ----------------------------------------------------
# Se la riga non entra, l'utente appena creato sarebbe una credenziale valida
# senza postazione: un accesso che non si vede da nessuna schermata. Si ripete
# la stessa email, l'utente non si crea, e non deve restarne traccia in piu'.

prima="$(db_query "select count(*) from auth.users")"
atteso 400 "un'email gia' usata viene rifiutata" "$ADMIN" \
  "{\"name\":\"Doppione\",\"role\":\"sala\",\"email\":\"$NUOVA\",\"password\":\"password-lunga\"}"
dopo="$(db_query "select count(*) from auth.users")"
if [ "$prima" != "$dopo" ]; then
  echo "FAIL: un tentativo fallito ha lasciato un utente orfano ($prima -> $dopo)" >&2; exit 1
fi

# Pulizia: l'harness non lascia postazioni in giro per le suite successive.
db_query "delete from stations where auth_user_id = (select id from auth.users where email = '$NUOVA');
          delete from auth.users where email = '$NUOVA';" >/dev/null

echo "OK: crea-postazione"
