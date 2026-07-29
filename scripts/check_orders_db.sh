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
assert f "authenticated non inserisce righe direttamente" \
  "select has_table_privilege('authenticated', 'order_lines', 'insert')"
assert f "authenticated non scrive submission direttamente" \
  "select has_table_privilege('authenticated', 'order_submissions', 'insert')"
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
assert t "submit_order usa security definer" \
  "select prosecdef from pg_proc where oid = 'public.submit_order(uuid,uuid,int,uuid,jsonb)'::regprocedure"
assert t "authenticated esegue submit_order" \
  "select has_function_privilege('authenticated','submit_order(uuid,uuid,int,uuid,jsonb)','execute')"
assert f "PUBLIC non esegue submit_order" \
  "select has_function_privilege('public','submit_order(uuid,uuid,int,uuid,jsonb)','execute')"
assert t "RLS attiva sulle submission" \
  "select relrowsecurity from pg_class where oid='public.order_submissions'::regclass"

assert_sql_succeeds "submission atomica/idempotente, snapshot e identita variante" "
begin;
update menu_items
  set variants = variants ||
    '[{\"name\":\"Bufala\",\"price_delta_cents\":350}]'::jsonb
  where name = 'Margherita';
select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table_1 uuid;
  v_table_2 uuid;
  v_table_3 uuid;
  v_staff uuid;
  v_item uuid;
  v_submission uuid := gen_random_uuid();
  v_failed_submission uuid := gen_random_uuid();
  v_pair_submission uuid := gen_random_uuid();
  v_first_ids uuid[];
  v_retry_ids uuid[];
  v_line uuid;
  v_count int;
begin
  select id into v_table_1 from tables where name = '1';
  select id into v_table_2 from tables where name = '2';
  select id into v_table_3 from tables where name = '3';
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';

  begin
    insert into orders (table_id, covers) values (v_table_1, 2);
    raise exception 'insert diretto orders consentito';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into order_lines (order_id, menu_item_id, quantity)
      values (gen_random_uuid(), v_item, 1);
    raise exception 'insert diretto order_lines consentito';
  exception when insufficient_privilege then null;
  end;

  select array_agg(id order by id)
    into v_first_ids
    from submit_order(
      v_submission, v_table_1, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', jsonb_build_array(jsonb_build_object(
          'name', 'Bufala', 'price_delta_cents', 250)),
        'note', 'ben cotta', 'course', 1))
    );
  select array_agg(id order by id)
    into v_retry_ids
    from submit_order(
      v_submission, v_table_1, 99, null,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', gen_random_uuid(), 'quantity', 99,
        'variants', '[]'::jsonb, 'course', 9))
    );
  if v_first_ids is null or v_first_ids is distinct from v_retry_ids then
    raise exception 'retry idempotente non restituisce le righe autorevoli';
  end if;
  if (select count(*) from order_lines where submission_id = v_submission) <> 1 then
    raise exception 'retry ha duplicato le righe';
  end if;

  -- Stessa submission su un altro tavolo: deve rifiutare, non rispondere
  -- con le righe del primo tavolo facendo credere alla sala di aver ordinato.
  begin
    perform submit_order(
      v_submission, v_table_2, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', '[]'::jsonb, 'course', 1))
    );
    raise exception 'submission riusata su un altro tavolo accettata';
  exception when check_violation then null;
  end;
  if exists (select 1 from orders where table_id = v_table_2 and status = 'aperto') then
    raise exception 'submission su altro tavolo ha aperto una comanda';
  end if;

  select id into v_line from order_lines where submission_id = v_submission;
  update order_lines set status = 'in_preparazione' where id = v_line;
  if (select status from order_lines where id = v_line) <> 'in_preparazione' then
    raise exception 'aggiornamento stato negato';
  end if;

  begin
    perform submit_order(
      v_failed_submission, v_table_2, 2, v_staff,
      jsonb_build_array(
        jsonb_build_object(
          'menu_item_id', v_item, 'quantity', 1,
          'variants', '[]'::jsonb, 'course', 1),
        jsonb_build_object(
          'menu_item_id', gen_random_uuid(), 'quantity', 1,
          'variants', '[]'::jsonb, 'course', 1)
      )
    );
    raise exception 'submission parziale accettata';
  exception when foreign_key_violation then null;
  end;
  if exists (select 1 from orders where table_id = v_table_2 and status = 'aperto') then
    raise exception 'ordine non rollbackato dopo errore riga';
  end if;
  if exists (
    select 1 from order_lines where submission_id = v_failed_submission
  ) then
    raise exception 'riga precedente al fallimento non rollbackata';
  end if;
  select count(*) into v_count
    from submit_order(
      v_failed_submission, v_table_2, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', '[]'::jsonb, 'course', 1))
    );
  if v_count <> 1 then
    raise exception 'identita submission rimasta dopo rollback';
  end if;

  begin
    perform submit_order(
      gen_random_uuid(), v_table_3, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', jsonb_build_array(
          jsonb_build_object('name', 'Bufala', 'price_delta_cents', 250),
          jsonb_build_object('name', 'Bufala', 'price_delta_cents', 250)),
        'course', 1))
    );
    raise exception 'coppia variante duplicata accettata';
  exception when check_violation then null;
  end;

  select count(*) into v_count
    from submit_order(
      v_pair_submission, v_table_3, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', jsonb_build_array(
          jsonb_build_object('name', 'Bufala', 'price_delta_cents', 250),
          jsonb_build_object('name', 'Bufala', 'price_delta_cents', 350)),
        'course', 1))
    ) submitted
    where submitted.unit_price_cents = 1400
      and submitted.variants =
        '[{\"name\":\"Bufala\",\"price_delta_cents\":250},
          {\"name\":\"Bufala\",\"price_delta_cents\":350}]'::jsonb;
  if v_count <> 1 then
    raise exception 'varianti stesso nome con delta diversi non preservate';
  end if;

  begin
    perform submit_order(
      gen_random_uuid(), (select id from tables where name = '4'), 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', jsonb_build_array(jsonb_build_object('name', 'Bufala')),
        'course', 1))
    );
    raise exception 'variante malformata accettata';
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
  select id into v_line from order_lines order by created_at limit 1;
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
begin
  select id into v_table from tables where name = 'D1';
  select id into v_staff from staff where name = 'Mario';
  select id into v_item from menu_items where name = 'Margherita';
  begin
    perform submit_order(
      gen_random_uuid(), v_table, 2, v_staff,
      jsonb_build_array(jsonb_build_object(
        'menu_item_id', v_item, 'quantity', 1,
        'variants', '[]'::jsonb, 'course', 1))
    );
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
  select id into v_table from tables where name = 'D2';
  select id into v_staff from staff where name = 'Mario';
  begin
    perform submit_order(gen_random_uuid(), v_table, 2, v_staff, '[]'::jsonb);
    raise exception 'cucina invia comande';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

assert_sql_succeeds "batch SQL NULL non consuma identita o apre ordini" "
begin;
select set_config('plan3.null_submission_id', gen_random_uuid()::text, true);
select set_config(
  'plan3.null_table_id', (select id::text from tables where name = '4'), true
);
select set_config(
  'plan3.null_staff_id', (select id::text from staff where name = 'Mario'), true
);
select set_config(
  'plan3.null_item_id', (select id::text from menu_items where name = 'Bruschetta'), true
);
do \$\$
begin
  if exists (
    select 1 from orders
    where table_id = current_setting('plan3.null_table_id')::uuid
      and status = 'aperto'
  ) then
    raise exception 'fixture tavolo 4 gia occupata';
  end if;
end
\$\$;

select set_config('request.jwt.claims',
  '{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
begin
  begin
    perform submit_order(
      current_setting('plan3.null_submission_id')::uuid,
      current_setting('plan3.null_table_id')::uuid,
      2,
      current_setting('plan3.null_staff_id')::uuid,
      null
    );
    raise exception 'batch SQL NULL accettato';
  exception when check_violation then null;
  end;
end
\$\$;

reset role;
do \$\$
begin
  if exists (
    select 1 from orders
    where table_id = current_setting('plan3.null_table_id')::uuid
      and status = 'aperto'
  ) then
    raise exception 'batch SQL NULL ha aperto un ordine';
  end if;
  if exists (
    select 1 from order_submissions
    where id = current_setting('plan3.null_submission_id')::uuid
  ) then
    raise exception 'batch SQL NULL ha consumato la submission';
  end if;
end
\$\$;

set local role authenticated;
do \$\$
declare
  v_count int;
begin
  select count(*) into v_count
  from submit_order(
    current_setting('plan3.null_submission_id')::uuid,
    current_setting('plan3.null_table_id')::uuid,
    2,
    current_setting('plan3.null_staff_id')::uuid,
    jsonb_build_array(jsonb_build_object(
      'menu_item_id', current_setting('plan3.null_item_id')::uuid,
      'quantity', 1,
      'variants', '[]'::jsonb,
      'course', 1
    ))
  );
  if v_count <> 1 then
    raise exception 'retry valido dopo SQL NULL non riuscito';
  end if;
end
\$\$;

reset role;
do \$\$
begin
  if (select count(*) from order_submissions
      where id = current_setting('plan3.null_submission_id')::uuid) <> 1 then
    raise exception 'retry valido non ha creato la submission';
  end if;
  if (select count(*) from order_lines
      where submission_id = current_setting('plan3.null_submission_id')::uuid) <> 1 then
    raise exception 'retry valido non ha creato la riga';
  end if;
end
\$\$;
rollback;"

assert_sql_succeeds "il piatto pronto si vede sulla mappa di sala" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare v_table uuid; v_staff uuid; v_item uuid; v_line uuid; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',1,
                      'variants','[]'::jsonb,'course',1)));
  select id into v_line from order_lines where submission_id=v_sub;
  if (select ready_count from table_status where table_id=v_table) <> 0 then
    raise exception 'conteggio pronti sporco prima che la cucina tocchi';
  end if;
  update order_lines set status='pronta' where id=v_line;
  if (select ready_count from table_status where table_id=v_table) <> 1 then
    raise exception 'il piatto pronto non arriva in sala';
  end if;
  update order_lines set status='servita' where id=v_line;
  if (select ready_count from table_status where table_id=v_table) <> 0 then
    raise exception 'il piatto servito conta ancora come da ritirare';
  end if;
end
\$\$;
rollback;"

echo "ORDER DB OK"
