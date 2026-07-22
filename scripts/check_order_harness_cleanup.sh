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

assert_forced_failure_cleans_table() {
  local label="$1" table_name="$2" script="$3"
  local output status table_id
  output="$(mktemp)"

  set +e
  TASK1_TEST_FORCE_FAILURE=1 "$script" >"$output" 2>&1
  status=$?
  set -e

  if [ "$status" -ne 1 ]; then
    echo "FAIL: $label non ha preservato l'exit status forzato 1 (ottenuto $status)" >&2
    cat "$output" >&2
    rm -f "$output"
    return 1
  fi

  table_id="$(db_query "select id from tables where name = '$table_name'")"
  if [ "$(db_query "select count(*) from orders where table_id = '$table_id' and status = 'aperto'")" != "0" ]; then
    echo "FAIL: $label ha lasciato una comanda fixture aperta" >&2
    cat "$output" >&2
    rm -f "$output"
    return 1
  fi

  rm -f "$output"
}

failed=0
assert_forced_failure_cleans_table "concorrenza open_order" "D2" \
  ./scripts/check_open_order_concurrency.sh || failed=1
assert_forced_failure_cleans_table "lock riga ordine" "D1" \
  ./scripts/check_order_line_lock.sh || failed=1

if [ "$failed" -ne 0 ]; then
  exit 1
fi

echo "ORDER HARNESS CLEANUP OK"
