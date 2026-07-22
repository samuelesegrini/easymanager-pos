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

table_id="$(db_query "select id from tables where name = 'D1'")"
staff_id="$(db_query "select id from staff where name = 'Mario'")"
item_id="$(db_query "select id from menu_items where name = 'Margherita'")"
submission_id="$(db_query "select gen_random_uuid()")"

if [ -z "$table_id" ] || [ -z "$staff_id" ] || [ -z "$item_id" ] \
   || [ -z "$submission_id" ]; then
  echo "ERROR: seed mancante per il test di lock." >&2
  exit 1
fi

if [ "$(db_query "select count(*) from orders where table_id = '$table_id' and status = 'aperto'")" != "0" ]; then
  echo "ERROR: il tavolo D1 deve essere libero prima del test di lock." >&2
  exit 1
fi

order_id=""
line_pid=""
line_output="$(mktemp)"
close_output="$(mktemp)"

cleanup() {
  local status=$?
  if [ -n "$line_pid" ]; then
    wait "$line_pid" || true
  fi
  if [[ "$order_id" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
    db_query "delete from orders where id = '$order_id'" >/dev/null 2>&1 || true
  fi
  rm -f "$line_output" "$close_output"
  trap - EXIT
  exit "$status"
}
trap cleanup EXIT

order_id="$(docker exec -i "$CONTAINER" psql -q -U postgres -d postgres -tAc "
  begin;
  set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
  set local role authenticated;
  select open_order('$table_id', 2, '$staff_id');
  commit;" | tr -d '[:space:]')"

if [ -z "$order_id" ]; then
  echo "FAIL: impossibile aprire la comanda per il test di lock." >&2
  exit 1
fi

if [ "${TASK1_TEST_FORCE_FAILURE:-}" = "1" ]; then
  echo "FORCED: cleanup fixture lock riga ordine" >&2
  exit 1
fi

docker exec -i "$CONTAINER" psql -q -v ON_ERROR_STOP=1 -U postgres -d postgres -tAc "
  begin;
  set local application_name = 'task1_order_line_lock';
  set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
  set local role authenticated;
  select count(*) from submit_order(
    '$submission_id', '$table_id', 2, '$staff_id',
    '[{\"menu_item_id\":\"$item_id\",\"quantity\":1,
       \"variants\":[],\"note\":null,\"course\":1}]'::jsonb
  );
  select pg_sleep(3);
  commit;" >"$line_output" 2>&1 &
line_pid=$!

for _ in $(seq 1 40); do
  if [ "$(db_query "
    select count(*) from pg_stat_activity
    where application_name = 'task1_order_line_lock'
      and state = 'active'
      and wait_event_type = 'Timeout'
      and wait_event = 'PgSleep'")" = "1" ]; then
    break
  fi
  sleep 0.05
done

if [ "$(db_query "
  select count(*) from pg_stat_activity
  where application_name = 'task1_order_line_lock'
    and state = 'active'
    and wait_event_type = 'Timeout'
    and wait_event = 'PgSleep'")" != "1" ]; then
  echo "FAIL: l'inserimento riga non ha acquisito il lock." >&2
  wait "$line_pid" || true
  exit 1
fi

if docker exec -i "$CONTAINER" psql -q -v ON_ERROR_STOP=1 -U postgres -d postgres -tAc "
  begin;
  set local lock_timeout = '250ms';
  set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
  set local role authenticated;
  update orders set status = 'chiuso', closed_at = now() where id = '$order_id';
  commit;" >"$close_output" 2>&1; then
  echo "FAIL: chiusura concorrente non bloccata dall'inserimento riga." >&2
  wait "$line_pid" || true
  exit 1
fi

wait "$line_pid"

if ! rg -q "lock timeout" "$close_output"; then
  echo "FAIL: chiusura concorrente non ha prodotto lock timeout." >&2
  cat "$close_output" >&2
  exit 1
fi

if [ "$(db_query "select status from orders where id = '$order_id'")" != "aperto" ]; then
  echo "FAIL: la chiusura concorrente ha modificato la comanda." >&2
  exit 1
fi

echo "ORDER LINE LOCK OK"
