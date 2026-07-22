create table rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  sort int not null default 0
);

create table tables (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms (id) on delete cascade,
  name text not null,
  seats int not null check (seats > 0),
  pos_x double precision not null default 0,
  pos_y double precision not null default 0,
  shape text not null default 'square' check (shape in ('square','round','rect')),
  unique (room_id, name)
);

create table orders (
  id uuid primary key default gen_random_uuid(),
  table_id uuid references tables (id),
  channel text not null default 'sala' check (channel in ('sala','asporto','delivery')),
  covers int not null default 1 check (covers > 0),
  waiter_id uuid references staff (id),
  status text not null default 'aperto' check (status in ('aperto','chiuso','annullato')),
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  constraint sala_needs_table check (channel <> 'sala' or table_id is not null)
);

create unique index orders_one_open_per_table
  on orders (table_id) where status = 'aperto' and table_id is not null;

create table order_submissions (
  id uuid primary key,
  order_id uuid not null references orders (id) on delete cascade,
  created_at timestamptz not null default now()
);

create table order_lines (
  id uuid primary key default gen_random_uuid(),
  submission_id uuid not null references order_submissions (id) on delete cascade,
  order_id uuid not null references orders (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id),
  item_name text not null,
  unit_price_cents int not null check (unit_price_cents >= 0),
  department text not null,
  quantity int not null check (quantity > 0),
  variants jsonb not null default '[]'::jsonb
    check (jsonb_typeof(variants) = 'array'),
  note text,
  course int not null default 1 check (course > 0),
  status text not null default 'inviata'
    check (status in ('inviata','in_preparazione','pronta','servita')),
  created_at timestamptz not null default now()
);

create index order_lines_by_order on order_lines (order_id);
create index order_lines_by_submission on order_lines (submission_id);
create index order_lines_by_department on order_lines (department, status);

alter table rooms enable row level security;
alter table tables enable row level security;
alter table orders enable row level security;
alter table order_submissions enable row level security;
alter table order_lines enable row level security;

grant select on rooms, tables to authenticated;
grant insert, update, delete on rooms, tables to authenticated;
grant select on orders to authenticated;
grant update (status, closed_at) on orders to authenticated;
grant select on order_lines to authenticated;
grant update (status) on order_lines to authenticated;
revoke all on order_submissions from anon, authenticated;
revoke insert on order_lines from anon, authenticated;
revoke truncate, trigger, references
  on rooms, tables, orders, order_submissions, order_lines
  from anon, authenticated;

create policy read_rooms on rooms for select to authenticated using (true);
create policy read_tables on tables for select to authenticated using (true);
create policy read_orders on orders for select to authenticated using (true);
create policy read_order_lines on order_lines for select to authenticated using (true);

create policy admin_write_rooms on rooms for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_tables on tables for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy staff_update_orders on orders for update to authenticated
  using (station_role() in ('sala','cassa','admin'))
  with check (station_role() in ('sala','cassa','admin'));
create policy staff_update_line_status on order_lines for update to authenticated
  using (station_role() in ('sala','cassa','cucina','admin'))
  with check (station_role() in ('sala','cassa','cucina','admin'));

create view table_status with (security_invoker = true) as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied
from tables t
left join orders o on o.table_id = t.id and o.status = 'aperto';
grant select on table_status to authenticated;

create or replace function open_order(p_table_id uuid, p_covers int, p_waiter_id uuid)
returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  result uuid;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad aprire comande' using errcode = '42501';
  end if;

  insert into orders (table_id, covers, waiter_id)
  values (p_table_id, p_covers, p_waiter_id)
  on conflict (table_id)
    where status = 'aperto' and table_id is not null
    do nothing
  returning id into result;

  if result is null then
    select id into result from orders
      where table_id = p_table_id and status = 'aperto';
  end if;
  if result is null then
    raise exception 'open_order concorrente da riprovare' using errcode = '40001';
  end if;
  return result;
end;
$$;
revoke execute on function open_order(uuid, int, uuid) from public, anon;
grant execute on function open_order(uuid, int, uuid) to authenticated;

create or replace function snapshot_order_line()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  menu_row menu_items%rowtype;
  selected jsonb;
  matched_delta int;
  delta_total bigint := 0;
  final_price bigint;
begin
  perform 1 from orders
    where id = new.order_id and status = 'aperto'
    for share;
  if not found then
    raise exception 'la comanda non e aperta' using errcode = '23514';
  end if;

  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then
    raise exception 'piatto inesistente' using errcode = '23503';
  end if;
  if menu_row.sold_out then
    raise exception 'piatto esaurito' using errcode = '23514';
  end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514';
  end if;
  if exists (
    select 1 from jsonb_array_elements(new.variants) value
    group by value having count(*) > 1
  ) then
    raise exception 'variante duplicata' using errcode = '23514';
  end if;

  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514';
    end if;
    if (select array_agg(key order by key)
          from jsonb_object_keys(selected) key) is distinct from
        array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514';
    end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514';
    end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int =
            (selected->>'price_delta_cents')::int
      limit 1;
    if not found then
      raise exception 'variante non presente nel menu' using errcode = '23514';
    end if;
    delta_total := delta_total + matched_delta;
  end loop;

  final_price := menu_row.price_cents::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003';
  end if;
  new.item_name := menu_row.name;
  new.unit_price_cents := final_price::int;
  new.department := menu_row.department;
  return new;
end;
$$;
revoke execute on function snapshot_order_line() from public, anon, authenticated;
create trigger order_lines_snapshot_menu
  before insert on order_lines
  for each row execute function snapshot_order_line();

create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke execute on function prevent_order_line_snapshot_change()
  from public, anon, authenticated;
create trigger order_lines_prevent_snapshot_change
  before update on order_lines
  for each row execute function prevent_order_line_snapshot_change();

create or replace function submit_order(
  p_submission_id uuid,
  p_table_id uuid,
  p_covers int,
  p_waiter_id uuid,
  p_lines jsonb
)
returns setof order_lines
language plpgsql
security definer
set search_path = public, pg_temp as $$
declare
  result_order_id uuid;
  input_line jsonb;
begin
  if station_role() not in ('sala', 'cassa', 'admin') then
    raise exception 'ruolo non autorizzato ad inviare comande' using errcode = '42501';
  end if;
  if p_submission_id is null or p_table_id is null then
    raise exception 'submission e tavolo sono obbligatori' using errcode = '23502';
  end if;
  if p_covers <= 0 then
    raise exception 'coperti non validi' using errcode = '23514';
  end if;
  if p_lines is null
     or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) = 0 then
    raise exception 'la submission deve contenere righe' using errcode = '23514';
  end if;

  -- Serializza due retry contemporanei prima di qualsiasi effetto collaterale.
  perform pg_advisory_xact_lock(hashtextextended(p_submission_id::text, 0));

  select order_id into result_order_id
    from order_submissions
    where id = p_submission_id;
  if found then
    -- Stessa submission su un altro tavolo: non è un retry, è un errore del
    -- client. Rispondere "ok" con le righe del primo tavolo farebbe credere
    -- alla sala di aver ordinato dove non ha ordinato.
    if not exists (
      select 1 from orders
      where id = result_order_id and table_id = p_table_id
    ) then
      raise exception 'submission gia usata per un altro tavolo'
        using errcode = '23514';
    end if;
    return query
      select line.*
      from order_lines line
      where line.submission_id = p_submission_id
      order by line.course, line.created_at, line.id;
    return;
  end if;

  for input_line in select value from jsonb_array_elements(p_lines) loop
    if jsonb_typeof(input_line) <> 'object'
       or not (input_line ? 'menu_item_id')
       or not (input_line ? 'quantity') then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
    if exists (
      select 1 from jsonb_object_keys(input_line) key
      where key not in ('menu_item_id', 'quantity', 'variants', 'note', 'course')
    ) then
      raise exception 'campi riga submission non validi' using errcode = '23514';
    end if;
    if jsonb_typeof(input_line->'menu_item_id') <> 'string'
       or jsonb_typeof(input_line->'quantity') <> 'number'
       or (input_line->>'quantity') !~ '^-?[0-9]+$'
       or (input_line ? 'variants'
           and jsonb_typeof(input_line->'variants') <> 'array')
       or (input_line ? 'course'
           and (jsonb_typeof(input_line->'course') <> 'number'
                or (input_line->>'course') !~ '^-?[0-9]+$'))
       or (input_line ? 'note'
           and jsonb_typeof(input_line->'note') not in ('string', 'null')) then
      raise exception 'riga submission malformata' using errcode = '23514';
    end if;
  end loop;

  result_order_id := open_order(p_table_id, p_covers, p_waiter_id);
  insert into order_submissions (id, order_id)
    values (p_submission_id, result_order_id);

  for input_line in select value from jsonb_array_elements(p_lines) loop
    insert into order_lines (
      submission_id, order_id, menu_item_id, quantity, variants, note, course
    ) values (
      p_submission_id,
      result_order_id,
      (input_line->>'menu_item_id')::uuid,
      (input_line->>'quantity')::int,
      coalesce(input_line->'variants', '[]'::jsonb),
      input_line->>'note',
      coalesce((input_line->>'course')::int, 1)
    );
  end loop;

  return query
    select line.*
    from order_lines line
    where line.submission_id = p_submission_id
    order by line.course, line.created_at, line.id;
end;
$$;
revoke execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  from public, anon;
grant execute on function submit_order(uuid, uuid, int, uuid, jsonb)
  to authenticated;

alter publication supabase_realtime add table orders;
alter publication supabase_realtime add table order_lines;
