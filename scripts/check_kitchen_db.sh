#!/bin/bash
set -euo pipefail

CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"

if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2
  exit 1
fi

db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }

assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2
    exit 1
  fi
}

assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then
    echo "FAIL: $label" >&2
    exit 1
  fi
}

assert t "kitchen_lines e security_invoker" \
  "select coalesce((select 'security_invoker=true' = any(reloptions)
                    from pg_class where relname='kitchen_lines'), false)"
assert t "authenticated legge kitchen_lines" \
  "select has_table_privilege('authenticated','kitchen_lines','select')"

assert_sql_succeeds "kitchen_lines mostra le righe vive e nasconde servite/chiuse" "
begin;
select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_dep text;
  v_line uuid; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name = '1';
  select id into v_staff from staff where name = 'Mario';
  select id, department into v_item, v_dep from menu_items where name = 'Margherita';

  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', v_item, 'quantity', 1, 'variants', '[]'::jsonb, 'course', 1)));
  select id into v_line from order_lines where submission_id = v_sub;

  if (select count(*) from kitchen_lines where id = v_line and department = v_dep) <> 1 then
    raise exception 'riga viva non presente in kitchen_lines';
  end if;
  if (select table_name from kitchen_lines where id = v_line) <> '1' then
    raise exception 'kitchen_lines non riporta il nome del tavolo';
  end if;

  update order_lines set status = 'servita' where id = v_line;
  if exists (select 1 from kitchen_lines where id = v_line) then
    raise exception 'riga servita ancora presente in kitchen_lines';
  end if;
end
\$\$;
rollback;"

echo "KITCHEN DB OK"
