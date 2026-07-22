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

assert() {
  local expected="$1" label="$2" sql="$3"
  local actual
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

assert f "authenticated non inserisce ordini direttamente" \
  "select has_table_privilege('authenticated', 'orders', 'insert')"
assert f "authenticated non propone item_name congelato" \
  "select has_column_privilege('authenticated', 'order_lines', 'item_name', 'insert')"
assert f "authenticated non propone unit_price_cents congelato" \
  "select has_column_privilege('authenticated', 'order_lines', 'unit_price_cents', 'insert')"
assert f "authenticated non propone department congelato" \
  "select has_column_privilege('authenticated', 'order_lines', 'department', 'insert')"
assert f "authenticated non propone status iniziale" \
  "select has_column_privilege('authenticated', 'order_lines', 'status', 'insert')"
assert t "open_order usa security definer" \
  "select prosecdef from pg_proc where oid = 'public.open_order(uuid,int,uuid)'::regprocedure"

assert_sql_succeeds "privilegi, RLS e invarianti delle righe ordine" "
begin;
select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid;
  v_staff uuid;
  v_item uuid;
  v_order uuid;
  v_line uuid;
begin
  select id into v_table from tables where name = '1';
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';

  begin
    insert into orders (table_id, covers) values (v_table, 2);
    raise exception 'insert diretto orders consentito';
  exception when insufficient_privilege then null;
  end;

  v_order := open_order(v_table, 2, v_staff);

  begin
    insert into order_lines
      (order_id, menu_item_id, item_name, unit_price_cents, department, quantity)
    values (v_order, v_item, 'falso', 1, 'falso', 1);
    raise exception 'campi snapshot accettati dal client';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into order_lines (order_id, menu_item_id, quantity, variants)
      values (v_order, v_item, 1, '[{\"name\":\"Bufala\"}]'::jsonb);
    raise exception 'variante malformata accettata';
  exception when check_violation then null;
  end;

  begin
    insert into order_lines (order_id, menu_item_id, quantity, variants)
      values (v_order, v_item, 1,
        '[{\"name\":\"Bufala\",\"price_delta_cents\":250},
          {\"name\":\"Bufala\",\"price_delta_cents\":250}]'::jsonb);
    raise exception 'variante duplicata accettata';
  exception when check_violation then null;
  end;

  begin
    insert into order_lines (order_id, menu_item_id, quantity, variants)
      values (v_order, v_item, 1,
        '[{\"name\":\"Sconosciuta\",\"price_delta_cents\":0}]'::jsonb);
    raise exception 'variante sconosciuta accettata';
  exception when check_violation then null;
  end;

  begin
    insert into order_lines (order_id, menu_item_id, quantity, variants)
      values (v_order, v_item, 1,
        '[{\"name\":\"Bufala\",\"price_delta_cents\":250,\"extra\":true}]'::jsonb);
    raise exception 'chiave extra variante accettata';
  exception when check_violation then null;
  end;

  insert into order_lines (order_id, menu_item_id, quantity, variants)
    values (v_order, v_item, 1,
      '[{\"name\":\"Bufala\",\"price_delta_cents\":250}]'::jsonb)
    returning id into v_line;

  begin
    update order_lines set unit_price_cents = 1 where id = v_line;
    raise exception 'snapshot aggiornabile';
  exception when insufficient_privilege then null;
  end;

  update order_lines set status = 'in_preparazione' where id = v_line;
  if (select status from order_lines where id = v_line) <> 'in_preparazione' then
    raise exception 'aggiornamento stato negato';
  end if;

  update orders set status = 'chiuso', closed_at = now() where id = v_order;
  begin
    insert into order_lines (order_id, menu_item_id, quantity)
      values (v_order, v_item, 1);
    raise exception 'riga su ordine chiuso accettata';
  exception when check_violation then null;
  end;

  begin
    insert into rooms (name) values ('non autorizzata');
    raise exception 'sala modifica rooms';
  exception when insufficient_privilege then null;
  end;
end
\$\$;

reset role;
do \$\$
declare
  v_line uuid;
begin
  select l.id into v_line
    from order_lines l
    join orders o on o.id = l.order_id
    join tables t on t.id = o.table_id
    where t.name = '1';
  begin
    update order_lines set department = 'falso' where id = v_line;
    raise exception 'snapshot modificabile dal proprietario tabella';
  exception when check_violation then null;
  end;
end
\$\$;
update menu_items set sold_out = true where name = 'Margherita';
select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid;
  v_staff uuid;
  v_item uuid;
  v_order uuid;
begin
  select id into v_table from tables where name = '2';
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';
  v_order := open_order(v_table, 2, v_staff);
  begin
    insert into order_lines (order_id, menu_item_id, quantity)
      values (v_order, v_item, 1);
    raise exception 'piatto esaurito accettato';
  exception when check_violation then null;
  end;
end
\$\$;

select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
do \$\$
declare
  v_table uuid;
  v_staff uuid;
begin
  select id into v_table from tables where name = '3';
  select id into v_staff from staff where name = 'Mario';
  begin
    perform open_order(v_table, 2, v_staff);
    raise exception 'cucina apre comande';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "ORDER DB OK"
