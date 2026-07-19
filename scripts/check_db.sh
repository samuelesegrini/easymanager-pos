#!/bin/bash
set -euo pipefail

# psql is not installed on this machine, so we can't connect directly to
# DB_URL like the brief's original script does. Instead, run every query
# through the Postgres container that `supabase start` launches.
CONTAINER="$(docker ps --filter "name=supabase_db" --format '{{.Names}}' | head -1)"

if [ -z "$CONTAINER" ]; then
  echo "ERROR: no running supabase_db container found. Run 'supabase start' first." >&2
  exit 1
fi

db_query() {
  docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"
}

db_query "select count(*) from stations"        | grep -qx "4"
db_query "select count(*) from staff"           | grep -qx "3"
db_query "select count(*) from menu_items"      | grep -qx "6"
db_query "select verify_pin(id, '1111') from staff where name='Mario'" | grep -qx "t"
db_query "select verify_pin(id, '0000') from staff where name='Mario'" | grep -qx "f"

echo "DB OK"
