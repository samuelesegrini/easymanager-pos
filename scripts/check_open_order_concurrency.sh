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

winner_output="$(mktemp)"
loser_output="$(mktemp)"
winner_pid=""
loser_pid=""
winner_uuid=""
loser_uuid=""

cleanup() {
  local status=$? pid candidate
  trap - EXIT

  for pid in "$winner_pid" "$loser_pid"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill "$pid" 2>/dev/null || true
    fi
  done
  for pid in "$winner_pid" "$loser_pid"; do
    if [ -n "$pid" ]; then
      wait "$pid" 2>/dev/null || true
    fi
  done

  for candidate in "$winner_uuid" "$loser_uuid" \
    "$(tr -d '[:space:]' <"$winner_output" 2>/dev/null || true)" \
    "$(tr -d '[:space:]' <"$loser_output" 2>/dev/null || true)"; do
    if [[ "$candidate" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]]; then
      db_query "delete from orders where id = '$candidate'" >/dev/null 2>&1 || true
    fi
  done
  rm -f "$winner_output" "$loser_output"
  exit "$status"
}
trap cleanup EXIT

docker exec -i "$CONTAINER" psql -q -v ON_ERROR_STOP=1 \
  -U postgres -d postgres -tAc "
    begin;
    set local application_name = 'plan3_open_order_winner';
    set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
    set local role authenticated;
    select open_order('$table_id', 2, '$staff_id');
    select pg_sleep(3);
    commit;" >"$winner_output" 2>&1 &
winner_pid=$!

winner_holding=0
for _ in $(seq 1 80); do
  if [ "$(db_query "
    select count(*) from pg_stat_activity
    where application_name = 'plan3_open_order_winner'
      and state = 'active'
      and wait_event_type = 'Timeout'
      and wait_event = 'PgSleep'")" = "1" ]; then
    winner_holding=1
    break
  fi
  sleep 0.05
done
if [ "$winner_holding" -ne 1 ]; then
  echo "FAIL: la sessione vincitrice non ha mantenuto aperta la transazione." >&2
  exit 1
fi

docker exec -i "$CONTAINER" psql -q -v ON_ERROR_STOP=1 \
  -U postgres -d postgres -tAc "
    begin;
    set local application_name = 'plan3_open_order_loser';
    set local request.jwt.claims = '{\"app_metadata\":{\"station_role\":\"sala\"}}';
    set local role authenticated;
    select open_order('$table_id', 4, '$staff_id');
    commit;" >"$loser_output" 2>&1 &
loser_pid=$!

loser_waiting=0
for _ in $(seq 1 80); do
  if [ "$(db_query "
    select count(*) from pg_stat_activity
    where application_name = 'plan3_open_order_loser'
      and wait_event_type = 'Lock'")" = "1" ]; then
    loser_waiting=1
    break
  fi
  sleep 0.05
done
if [ "$loser_waiting" -ne 1 ]; then
  echo "FAIL: la sessione perdente non e stata osservata in attesa di lock." >&2
  exit 1
fi

set +e
wait "$winner_pid"
winner_status=$?
wait "$loser_pid"
loser_status=$?
set -e

if [ "$winner_status" -ne 0 ] || [ "$loser_status" -ne 0 ]; then
  echo "FAIL: sessioni concorrenti fallite (winner=$winner_status loser=$loser_status)." >&2
  cat "$winner_output" "$loser_output" >&2
  exit 1
fi

winner_uuid="$(tr -d '[:space:]' <"$winner_output")"
loser_uuid="$(tr -d '[:space:]' <"$loser_output")"

if [ "${TASK1_TEST_FORCE_FAILURE:-}" = "1" ]; then
  echo "FORCED: cleanup fixture concorrenza open_order" >&2
  exit 1
fi

if [ -z "$winner_uuid" ] || [ "$winner_uuid" != "$loser_uuid" ]; then
  echo "FAIL: chiamate concorrenti hanno restituito UUID diversi ('$winner_uuid', '$loser_uuid')" >&2
  exit 1
fi

if [ "$(db_query "select count(*) from orders where id = '$winner_uuid' and table_id = '$table_id' and status = 'aperto'")" != "1" ]; then
  echo "FAIL: manca l'unica comanda aperta concorrente." >&2
  exit 1
fi

echo "OPEN ORDER CONCURRENCY OK: $winner_uuid"
