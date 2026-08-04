# Helper condivisi degli harness DB. Da sourcare, non da eseguire:
#   source "$(dirname "$0")/db_assert.sh"
#
# Gli harness precedenti al Piano 10 hanno questa stessa intestazione copiata
# dentro: non li si tocca (funzionano), ma da qui in avanti si prende da qui.
#
# psql non e' installato sull'host: ogni query passa dal container Postgres che
# `supabase start` lancia.
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi

# -q toglie i tag di comando (BEGIN/UPDATE 1/ROLLBACK): senza, un confronto
# esatto su uno script multi-statement non sarebbe mai possibile.
#
# Attenzione, per chi aggiunge asserzioni: `psql -c` non accetta i meta-comandi
# backslash (`\gset` e simili). Per portare un valore da uno statement al
# successivo si usa `set_config('em.qualcosa', ..., true)` e `current_setting`,
# come fanno tutti gli harness di questo progetto.
db_query() { docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "$1"; }

assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}
assert_sql_fails() {
  local label="$1" sql="$2"
  if db_query "$sql" >/dev/null 2>&1; then echo "FAIL: $label -- doveva fallire" >&2; exit 1; fi
}
# assert_sql_fails ingoia qualunque errore: un refuso nella query o una tabella
# inesistente lo farebbero passare esattamente come il rifiuto atteso. Dove il
# test protegge il denaro (o un confine di ruolo) si pretende l'SQLSTATE.
# psql lo stampa solo con VERBOSITY verbose, nella forma "ERROR:  42501: ...".
assert_sql_fails_with() {
  local expected="$1" label="$2" sql="$3" out
  if out="$(docker exec -i "$CONTAINER" psql -q -v VERBOSITY=verbose \
              -U postgres -d postgres -tAc "$sql" 2>&1)"; then
    echo "FAIL: $label -- doveva fallire con SQLSTATE $expected" >&2; exit 1
  fi
  case "$out" in
    *"ERROR:  ${expected}:"*) : ;;
    *) echo "FAIL: $label -- atteso SQLSTATE $expected, ottenuto: $out" >&2; exit 1 ;;
  esac
}
