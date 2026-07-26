create table products (
  id uuid primary key default gen_random_uuid(),
  barcode text unique,
  name text not null,
  unit text not null default 'pz',        -- pz, kg, l…
  min_stock numeric not null default 0,   -- soglia sotto cui va in lista spesa
  created_at timestamptz not null default now()
);

create table stock_movements (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references products (id) on delete cascade,
  quantity numeric not null,              -- >0 carico, <0 scarico
  lot text,
  expiry date,
  kind text not null check (kind in ('carico','scarico','rettifica')),
  order_line_id uuid references order_lines (id) on delete set null,
  staff_id uuid references staff (id),
  created_at timestamptz not null default now()
);
create index stock_movements_by_product on stock_movements (product_id);

create table recipe_items (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references menu_items (id) on delete cascade,
  product_id uuid not null references products (id) on delete cascade,
  quantity numeric not null check (quantity > 0),   -- per una unità del piatto
  unique (menu_item_id, product_id)
);

alter table products enable row level security;
alter table stock_movements enable row level security;
alter table recipe_items enable row level security;

grant select on products, stock_movements, recipe_items to authenticated;
grant insert, update, delete on products, recipe_items to authenticated;  -- admin via policy
-- I movimenti si scrivono solo via RPC (manuali) o trigger (ricetta): mai a mano,
-- altrimenti la giacenza diventa opinabile.
revoke insert, update, delete on stock_movements from anon, authenticated;
revoke truncate, trigger, references
  on products, stock_movements, recipe_items from anon, authenticated;

create policy read_products on products for select to authenticated using (true);
create policy read_movements on stock_movements for select to authenticated using (true);
create policy read_recipes on recipe_items for select to authenticated using (true);
create policy admin_write_products on products for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_recipes on recipe_items for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Scarico automatico per ricetta: a ogni riga di comanda inserita, un movimento
-- negativo per ogni ingrediente della distinta base. AFTER INSERT: la riga esiste
-- con la sua quantità finale. Gira dentro il definer di submit_order (che è l'unico
-- a inserire order_lines), quindi può scrivere su stock_movements. Un piatto senza
-- recipe_items non genera righe: nessun errore, nessuno scarico. Vale su ogni
-- canale (sala, asporto, delivery) perché sta sotto, sul dato.
create or replace function apply_recipe_scarico()
returns trigger language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  insert into stock_movements (product_id, quantity, kind, order_line_id)
  select r.product_id, -(r.quantity * new.quantity), 'scarico', new.id
  from recipe_items r
  where r.menu_item_id = new.menu_item_id;
  return new;
end;
$$;
revoke execute on function apply_recipe_scarico() from public, anon, authenticated;
create trigger order_lines_apply_recipe
  after insert on order_lines
  for each row execute function apply_recipe_scarico();

-- Movimenti manuali (carico, rettifica, scarico per spreco). Solo l'admin.
create or replace function record_movement(
  p_product_id uuid, p_quantity numeric, p_lot text, p_expiry date,
  p_kind text, p_staff_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare v_id uuid;
begin
  if station_role() <> 'admin' then
    raise exception 'ruolo non autorizzato a movimentare il magazzino' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity = 0 then
    raise exception 'quantità nulla' using errcode = '23514';
  end if;
  insert into stock_movements (product_id, quantity, lot, expiry, kind, staff_id)
    values (p_product_id, p_quantity, p_lot, p_expiry, p_kind, p_staff_id)
    returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function record_movement(uuid,numeric,text,date,text,uuid) from public, anon;
grant execute on function record_movement(uuid,numeric,text,date,text,uuid) to authenticated;

-- Giacenza = somma dei movimenti. Query, non contatore: non si disallinea mai.
create view product_stock with (security_invoker = true) as
select p.id as product_id, p.name, p.barcode, p.unit, p.min_stock,
       coalesce(sum(m.quantity), 0) as giacenza
from products p left join stock_movements m on m.product_id = p.id
group by p.id;
grant select on product_stock to authenticated;

-- I lotti in scadenza (carichi con data), i più prossimi prima. L'app filtra "entro N giorni".
create view expiring_lots with (security_invoker = true) as
select m.id, m.product_id, p.name, m.quantity, m.lot, m.expiry
from stock_movements m join products p on p.id = m.product_id
where m.kind = 'carico' and m.expiry is not null
order by m.expiry;
grant select on expiring_lots to authenticated;

-- Lista della spesa: prodotti sotto soglia.
create view shopping_list with (security_invoker = true) as
select product_id, name, unit, min_stock, giacenza
from product_stock where giacenza < min_stock;
grant select on shopping_list to authenticated;
