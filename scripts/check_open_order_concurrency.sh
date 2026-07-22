#!/bin/bash
set -euo pipefail

CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2
  exit 1
fi

db_query() {
  docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"
}

table_id="$(db_query "select id from tables where name = 'D2'")"
staff_id="$(db_query "select id from staff where name = 'Mario'")"

if [ -z "$table_id" ] || [ -z "$staff_id" ]; then
  echo "ERROR: seed mancante per il test concorrente." >&2
  exit 1
fi

if [ "$(db_query "select count(*) from orders where table_id = '$table_id' and status = 'aperto'")" != "0" ]; then
  echo "ERROR: il tavolo D2 deve essere libero prima del test concorrente." >&2
  exit 1
fi

call_open_order() {
  docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "
    begin;
    set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
    set local role authenticated;
    select open_order('$table_id', 2, '$staff_id');
    commit;"
}

first_output="$(mktemp)"
second_output="$(mktemp)"
first_uuid=""
second_uuid=""

cleanup() {
  local status=$? candidate
  for candidate in "$first_uuid" "$second_uuid" \
    "$(tr -d '[:space:]' <"$first_output" 2>/dev/null || true)" \
    "$(tr -d '[:space:]' <"$second_output" 2>/dev/null || true)"; do
    if [[ "$candidate" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
      db_query "delete from orders where id = '$candidate'" >/dev/null 2>&1 || true
    fi
  done
  rm -f "$first_output" "$second_output"
  trap - EXIT
  exit "$status"
}
trap cleanup EXIT

call_open_order >"$first_output" &
first_pid=$!
call_open_order >"$second_output" &
second_pid=$!
wait "$first_pid"
wait "$second_pid"

first_uuid="$(tr -d '[:space:]' <"$first_output")"
second_uuid="$(tr -d '[:space:]' <"$second_output")"

if [ "${TASK1_TEST_FORCE_FAILURE:-}" = "1" ]; then
  echo "FORCED: cleanup fixture concorrenza open_order" >&2
  exit 1
fi

if [ -z "$first_uuid" ] || [ "$first_uuid" != "$second_uuid" ]; then
  echo "FAIL: chiamate concorrenti hanno restituito UUID diversi ('$first_uuid', '$second_uuid')" >&2
  exit 1
fi

if [ "$(db_query "select count(*) from orders where id = '$first_uuid' and table_id = '$table_id' and status = 'aperto'")" != "1" ]; then
  echo "FAIL: manca l'unica comanda aperta concorrente." >&2
  exit 1
fi

echo "OPEN ORDER CONCURRENCY OK: $first_uuid"
