# Gli strumenti di Postgres per backup e ripristino. Da sourcare, non da eseguire.
#
# Girano in un container: sull'host non serve installare niente, e la versione
# e' sempre quella giusta (pg_dump rifiuta un server piu' nuovo di lui).
#
# L'indirizzo del database arriva da EM_DATABASE_URL e non da un argomento:
# contiene la password, e un argomento resta nella cronologia della shell e si
# legge nell'elenco dei processi.
PG_IMAGE="${EM_PG_IMAGE:-postgres:17-alpine}"
: "${EM_DATABASE_URL:?serve EM_DATABASE_URL, la stringa di connessione del progetto (Connect > Session pooler)}"

# Dal container, «localhost» e' il container: il database locale sta sull'host.
export EM_PG_URL="$(printf '%s' "$EM_DATABASE_URL" | sed -E 's#@(127\.0\.0\.1|localhost)([:/])#@host.docker.internal\2#')"

pg() {  # pg <comando con $EM_PG_URL dentro, fra apici singoli>
  docker run --rm -i --add-host host.docker.internal:host-gateway \
    -e EM_PG_URL "$PG_IMAGE" sh -c "$1"
}
pg_query() { printf '%s\n' "$1" | pg 'psql "$EM_PG_URL" -X -qAt -v ON_ERROR_STOP=1'; }
ultima_migrazione() { pg_query "select max(version) from supabase_migrations.schema_migrations"; }

# Tabella e numero di righe, letti da un dump in formato testo.
righe_del_dump() {
  awk '!dentro && /^COPY / { tabella = $2; n = 0; dentro = 1; next }
       dentro && /^\\\.$/ { print tabella "|" n; dentro = 0; next }
       dentro { n++ }' | LC_ALL=C sort
}
