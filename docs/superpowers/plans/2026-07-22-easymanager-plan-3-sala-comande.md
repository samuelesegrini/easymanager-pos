# easymanager Piano 3 — Sala e comande

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Il cameriere apre un tavolo dalla mappa della sala, compone la comanda con varianti strutturate, note e portate, la salva in modo economicamente integro e la stampa sulla stampante del reparto giusto senza perdere l'ordine se la carta fallisce.

**Architecture:** `FloorPlanManager` e `OrderTaking` sono feature package indipendenti e comunicano solo tramite i dati di `EMCore`; l'app li compone. PostgreSQL è l'autorità per nome, prezzo e reparto congelati. La sequenza salvataggio-prima-della-stampa vive in un servizio testabile di `OrderTaking`, mentre l'app fornisce `OrderRepository` e `HardwareRegistry` concreti.

**Tech Stack:** Swift 6 strict concurrency, SwiftUI, Swift Testing, Supabase (Postgres + Realtime), `EMHardwareKit`/`EMEpsonEPOS` dal Piano 2.

## Global Constraints

- iOS **17.0** minimo; app universale iPhone/iPad. `swift-tools-version: 6.0`, `.iOS(.v17)` + `.macOS(.v14)` in ogni package.
- I feature package non si importano tra loro: `FloorPlanManager` non importa `OrderTaking` e viceversa.
- L'unica dipendenza esterna resta `supabase-swift`, solo in `EMCore`.
- Il denaro è in centesimi interi (`Money` o `Int`); mai `Double` per importi.
- PostgreSQL congela nome, prezzo unitario finale e reparto: il client non può proporli né modificarli.
- Le varianti ordine sono oggetti `{name, price_delta_cents}` validati contro il menù; il delta entra nel prezzo unitario congelato.
- Un tavolo ha al massimo una comanda aperta anche con richieste concorrenti; i concorrenti ricevono lo stesso UUID.
- RLS su ogni tabella; sale/tavoli solo admin; sala/cassa/admin inseriscono comande; cucina aggiorna soltanto `order_lines.status`.
- Ogni comportamento non puramente visuale segue RED → GREEN; nessuna logica di invio resta non testata nell'app.
- Ogni commit termina con: `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Worktree: `/Users/zens/.codex/worktrees/plan-3-sala-comande/easymanager`; branch `codex/plan-3-sala-comande`; mai `main`.

**Design approvato:** `docs/superpowers/specs/2026-07-22-plan-3-corrections-design.md`.

---

### Task 1: Schema sala e comande con integrità economica

**Files:**
- Create: `supabase/migrations/00003_orders.sql`
- Modify: `supabase/seed.sql`
- Modify: `scripts/check_db.sh`
- Create: `scripts/check_orders_db.sh`
- Create: `scripts/check_open_order_concurrency.sh`
- Create: `scripts/check_order_line_lock.sh`
- Create: `scripts/check_order_harness_cleanup.sh`

**Interfaces:**
- Produces: `rooms`, `tables`, `orders`, `order_lines`; `table_status`; `open_order(uuid,int,uuid) -> uuid`.
- Guarantees: snapshot menù server-side; l'`INSERT` autenticato accetta
  l'associazione `order_id` fornita separatamente da `OrderRepository.addLines`
  più i soli campi di `NewOrderLine` (`menu_item_id`, `quantity`, `variants`,
  `note`, `course`), senza alcun campo snapshot/economico; varianti validate;
  righe soltanto su ordini aperti; una comanda aperta per tavolo anche sotto
  concorrenza con lo stesso UUID restituito; update riga limitato a `status`;
  anche il proprietario della tabella non può mutare i campi snapshot tramite
  `UPDATE`.

- [ ] **Step 1: Scrivi i controlli DB che falliscono**

In `scripts/check_db.sh`, dopo i controlli esistenti, aggiungi:

```bash
assert 2 "rooms seeded" "select count(*) from rooms"
assert 6 "tables seeded" "select count(*) from tables"
assert 0 "tavoli inizialmente liberi" \
  "select count(*) from table_status where occupied"
assert 9 "RLS attiva su tutte le tabelle applicative" \
  "select count(*) from pg_class
     where relnamespace='public'::regnamespace and relrowsecurity
       and relname in ('stations','staff','menu_categories','menu_items','devices',
                       'rooms','tables','orders','order_lines')"
assert t "table_status usa i privilegi del chiamante" \
  "select coalesce(reloptions @> array['security_invoker=true'], false)
     from pg_class where oid='public.table_status'::regclass"
assert f "authenticated NON modifica il prezzo congelato" \
  "select has_column_privilege('authenticated','order_lines','unit_price_cents','update')"
assert t "authenticated modifica lo stato riga" \
  "select has_column_privilege('authenticated','order_lines','status','update')"
assert f "PUBLIC NON esegue open_order" \
  "select has_function_privilege('public','open_order(uuid,int,uuid)','execute')"

assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then
    echo "FAIL: $label" >&2
    exit 1
  fi
}

assert_sql_succeeds "snapshot prezzo e varianti validato dal DB" "
begin;
do \$\$
declare
  v_order uuid;
  v_item uuid;
  v_line uuid;
  v_base int;
  v_snapshot int;
begin
  select id, price_cents into v_item, v_base
    from menu_items where name='Margherita';
  insert into orders (table_id, covers)
    select id, 2 from tables where name='1'
    returning id into v_order;
  insert into order_lines (order_id, menu_item_id, quantity, variants)
    values (v_order, v_item, 1,
            '[{\"name\":\"Bufala\",\"price_delta_cents\":250}]'::jsonb)
    returning id, unit_price_cents into v_line, v_snapshot;
  if v_snapshot <> v_base + 250 then
    raise exception 'prezzo variante non calcolato dal DB';
  end if;
  update menu_items set price_cents = price_cents + 100 where id = v_item;
  if (select unit_price_cents from order_lines where id=v_line) <> v_snapshot then
    raise exception 'prezzo storico modificato insieme al menu';
  end if;
end
\$\$;
rollback;"
```

Run:

```bash
cd /Users/zens/.codex/worktrees/plan-3-sala-comande/easymanager
./scripts/check_db.sh
```

Expected: FAIL con `relation "rooms" does not exist`.

- [ ] **Step 2: Crea la migrazione**

`supabase/migrations/00003_orders.sql`:

```sql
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

create table order_lines (
  id uuid primary key default gen_random_uuid(),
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
create index order_lines_by_department on order_lines (department, status);

alter table rooms enable row level security;
alter table tables enable row level security;
alter table orders enable row level security;
alter table order_lines enable row level security;

grant select on rooms, tables to authenticated;
grant insert, update, delete on rooms, tables to authenticated;
grant select on orders to authenticated;
grant update (status, closed_at) on orders to authenticated;
grant select on order_lines to authenticated;
grant insert (order_id, menu_item_id, quantity, variants, note, course)
  on order_lines to authenticated;
grant update (status) on order_lines to authenticated;
revoke truncate, trigger, references on rooms, tables, orders, order_lines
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
create policy staff_insert_lines on order_lines for insert to authenticated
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
    group by value->>'name' having count(*) > 1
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

alter publication supabase_realtime add table orders;
alter publication supabase_realtime add table order_lines;
```

- [ ] **Step 3: Aggiungi seed con varianti strutturate**

Sostituisci l'insert dei `menu_items` in `supabase/seed.sql` con:

```sql
insert into menu_items
  (category_id, name, price_cents, vat_rate, department, variants, sort)
select c.id, i.name, i.price, 10.00, i.dept, i.variants::jsonb, i.sort
from menu_categories c
join (values
  ('Antipasti','Bruschetta', 650, 'cucina',   '[]', 0),
  ('Antipasti','Tagliere',  1400, 'cucina',   '[]', 1),
  ('Pizze','Margherita',     800, 'pizzeria',
    '[{"name":"Bufala","price_delta_cents":250},{"name":"Senza basilico","price_delta_cents":0}]', 0),
  ('Pizze','Diavola',       1000, 'pizzeria',
    '[{"name":"Poco piccante","price_delta_cents":0}]', 1),
  ('Bar','Caffè',            120, 'bar',       '[]', 0),
  ('Bar','Spritz',           700, 'bar',       '[]', 1)
) as i(cat, name, price, dept, variants, sort) on i.cat = c.name;

insert into rooms (name, sort) values ('Sala', 0), ('Dehors', 1);

insert into tables (room_id, name, seats, pos_x, pos_y, shape)
select r.id, t.name, t.seats, t.x, t.y, t.shape
from rooms r
join (values
  ('Sala','1',  4,  50.0,  50.0, 'square'),
  ('Sala','2',  2, 160.0,  50.0, 'round'),
  ('Sala','3',  6,  50.0, 170.0, 'rect'),
  ('Sala','4',  4, 160.0, 170.0, 'square'),
  ('Dehors','D1', 2,  50.0,  50.0, 'round'),
  ('Dehors','D2', 4, 160.0,  50.0, 'square')
) as t(room, name, seats, x, y, shape) on t.room = r.name;
```

- [ ] **Step 4: Applica e verifica**

Run:

```bash
cd /Users/zens/.codex/worktrees/plan-3-sala-comande/easymanager
supabase db reset
./scripts/check_db.sh
./scripts/check_orders_db.sh
./scripts/check_open_order_concurrency.sh
./scripts/check_order_line_lock.sh
./scripts/check_order_harness_cleanup.sh
```

Expected: `DB OK`, `ORDER DB OK`, `OPEN ORDER CONCURRENCY OK: <uuid>` e
`ORDER LINE LOCK OK`, `ORDER HARNESS CLEANUP OK`.

Poi verifica il vincolo unico:

```bash
docker exec -i supabase_db_easymanager psql -U postgres -d postgres -v ON_ERROR_STOP=1 -c "
  begin;
  insert into orders (table_id, covers) select id, 2 from tables where name='1';
  insert into orders (table_id, covers) select id, 4 from tables where name='1';
  rollback;"
```

Expected: la seconda insert fallisce con `orders_one_open_per_table`.

- [ ] **Step 5: Commit**

```bash
git add supabase scripts/check_db.sh scripts/check_orders_db.sh \
  scripts/check_open_order_concurrency.sh scripts/check_order_line_lock.sh \
  scripts/check_order_harness_cleanup.sh \
  docs/superpowers/plans/2026-07-22-easymanager-plan-3-sala-comande.md
git commit -m "feat(db): schema sala con snapshot economico server-side

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: EMCore — contratti pubblici e repository sala/comande

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/Models.swift`
- Create: `Packages/EMCore/Sources/EMCore/OrderModels.swift`
- Create: `Packages/EMCore/Sources/EMCore/TableRepository.swift`
- Create: `Packages/EMCore/Sources/EMCore/OrderRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift`

**Interfaces:**
- Produces: `Room`, `TableStatus`, `OrderChannel`, `OrderStatus`, `Order`, `OrderVariant`, `OrderLineStatus`, `OrderLine`, `NewOrderLine`.
- Produces: `TableRepository.rooms()/tableStatus()` e `OrderRepository.openOrder/addLines/lines/closeOrder`.
- Constraint: `NewOrderLine` non contiene nome, prezzo o reparto; li decide PostgreSQL.

- [ ] **Step 1: Scrivi i test di integrazione che falliscono**

`Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct OrderRepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "sala1@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsRoomsAndTables() async throws {
        let repo = TableRepository(client: try await loggedClient())
        #expect(try await repo.rooms().map(\.name) == ["Sala", "Dehors"])
        #expect(try await repo.tableStatus().count == 6)
    }

    @Test func concurrentOpenReturnsTheSameOrder() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "2" })
        let repo = OrderRepository(client: client)

        async let first = repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        async let second = repo.openOrder(tableId: table.tableId, covers: 4, waiterId: nil)
        let (a, b) = try await (first, second)
        #expect(a == b)
        try await repo.closeOrder(a)
    }

    @Test func databaseSnapshotsVariantPriceAndDepartment() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "3" })
        let margherita = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = OrderRepository(client: client)
        let orderId = try await repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)

        try await repo.addLines(orderId: orderId, [
            NewOrderLine(
                menuItemId: margherita.id,
                quantity: 2,
                variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)],
                note: "ben cotta",
                course: 1
            )
        ])

        let line = try #require(try await repo.lines(orderId: orderId).first)
        #expect(line.itemName == "Margherita")
        #expect(line.unitPriceCents == margherita.priceCents + 250)
        #expect(line.department == "pizzeria")
        #expect(line.quantity == 2)
        #expect(line.variants == [OrderVariant(name: "Bufala", priceDeltaCents: 250)])
        #expect(line.note == "ben cotta")
        #expect(line.status == .inviata)
        try await repo.closeOrder(orderId)
    }

    @Test func closedOrderRejectsNewLinesAndFreesTable() async throws {
        let client = try await loggedClient()
        let tableRepo = TableRepository(client: client)
        let table = try #require(try await tableRepo.tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuRepository(client: client).items().first)
        let repo = OrderRepository(client: client)
        let orderId = try await repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)

        try await repo.closeOrder(orderId)
        #expect(try await tableRepo.tableStatus().first { $0.name == "D1" }?.occupied == false)
        await #expect(throws: (any Error).self) {
            try await repo.addLines(orderId: orderId, [
                NewOrderLine(menuItemId: item.id, quantity: 1)
            ])
        }
    }
}
```

- [ ] **Step 2: Verifica RED**

Run:

```bash
cd Packages/EMCore
EM_IT=1 swift test --filter OrderRepositoryIntegrationTests
```

Expected: FAIL a compilazione con `cannot find 'TableRepository' in scope`.

- [ ] **Step 3: Esponi initializer menù usabili dai feature package**

In `Packages/EMCore/Sources/EMCore/Models.swift`, cambia `MenuItem.Variant` in:

```swift
public struct Variant: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let priceDeltaCents: Int

    public init(name: String, priceDeltaCents: Int) {
        self.name = name
        self.priceDeltaCents = priceDeltaCents
    }

    enum CodingKeys: String, CodingKey {
        case name
        case priceDeltaCents = "price_delta_cents"
    }
}
```

Poi aggiungi prima del blocco `#if DEBUG`:

```swift
public extension MenuCategory {
    init(id: UUID, name: String, sort: Int) {
        self.id = id
        self.name = name
        self.sort = sort
    }
}

public extension MenuItem {
    init(id: UUID, categoryId: UUID, name: String, priceCents: Int,
         vatRate: Double, department: String, variants: [Variant],
         allergens: [String], soldOut: Bool, sort: Int) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.soldOut = soldOut
        self.sort = sort
    }
}
```

- [ ] **Step 4: Implementa i modelli ordine**

`Packages/EMCore/Sources/EMCore/OrderModels.swift`:

```swift
import Foundation

public struct Room: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public let name: String
    public let sort: Int

    public init(id: UUID, name: String, sort: Int) {
        self.id = id
        self.name = name
        self.sort = sort
    }
}

public struct TableStatus: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let tableId: UUID
    public let roomId: UUID
    public let name: String
    public let seats: Int
    public let posX: Double
    public let posY: Double
    public let shape: String
    public let orderId: UUID?
    public let covers: Int?
    public let openedAt: Date?
    public let occupied: Bool

    public var id: UUID { tableId }

    public init(tableId: UUID, roomId: UUID, name: String, seats: Int,
                posX: Double, posY: Double, shape: String, orderId: UUID?,
                covers: Int?, openedAt: Date?, occupied: Bool) {
        self.tableId = tableId
        self.roomId = roomId
        self.name = name
        self.seats = seats
        self.posX = posX
        self.posY = posY
        self.shape = shape
        self.orderId = orderId
        self.covers = covers
        self.openedAt = openedAt
        self.occupied = occupied
    }

    enum CodingKeys: String, CodingKey {
        case name, seats, shape, covers, occupied
        case tableId = "table_id"
        case roomId = "room_id"
        case posX = "pos_x"
        case posY = "pos_y"
        case orderId = "order_id"
        case openedAt = "opened_at"
    }
}

public enum OrderChannel: String, Codable, Sendable, CaseIterable {
    case sala, asporto, delivery
}

public enum OrderStatus: String, Codable, Sendable, CaseIterable {
    case aperto, chiuso, annullato
}

public struct Order: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let tableId: UUID?
    public let channel: OrderChannel
    public let covers: Int
    public let waiterId: UUID?
    public let status: OrderStatus
    public let openedAt: Date
    public let closedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, channel, covers, status
        case tableId = "table_id"
        case waiterId = "waiter_id"
        case openedAt = "opened_at"
        case closedAt = "closed_at"
    }
}

public struct OrderVariant: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let priceDeltaCents: Int

    public init(name: String, priceDeltaCents: Int) {
        self.name = name
        self.priceDeltaCents = priceDeltaCents
    }

    enum CodingKeys: String, CodingKey {
        case name
        case priceDeltaCents = "price_delta_cents"
    }
}

public enum OrderLineStatus: String, Codable, Sendable, CaseIterable {
    case inviata
    case inPreparazione = "in_preparazione"
    case pronta
    case servita
}

public struct OrderLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let menuItemId: UUID
    public let itemName: String
    public let unitPriceCents: Int
    public let department: String
    public let quantity: Int
    public let variants: [OrderVariant]
    public let note: String?
    public let course: Int
    public let status: OrderLineStatus
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, department, quantity, variants, note, course, status
        case orderId = "order_id"
        case menuItemId = "menu_item_id"
        case itemName = "item_name"
        case unitPriceCents = "unit_price_cents"
        case createdAt = "created_at"
    }
}

public struct NewOrderLine: Codable, Sendable, Equatable {
    public let menuItemId: UUID
    public let quantity: Int
    public let variants: [OrderVariant]
    public let note: String?
    public let course: Int

    public init(menuItemId: UUID, quantity: Int,
                variants: [OrderVariant] = [], note: String? = nil,
                course: Int = 1) {
        self.menuItemId = menuItemId
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
    }

    enum CodingKeys: String, CodingKey {
        case quantity, variants, note, course
        case menuItemId = "menu_item_id"
    }
}
```

- [ ] **Step 5: Implementa i repository**

`Packages/EMCore/Sources/EMCore/TableRepository.swift`:

```swift
import Foundation
import Supabase

public struct TableRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func rooms() async throws -> [Room] {
        try await client.from("rooms").select().order("sort").execute().value
    }

    public func tableStatus() async throws -> [TableStatus] {
        try await client.from("table_status").select()
            .order("room_id").order("name").execute().value
    }
}
```

`Packages/EMCore/Sources/EMCore/OrderRepository.swift`:

```swift
import Foundation
import Supabase

public struct OrderRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_table_id: UUID
            let p_covers: Int
            let p_waiter_id: UUID?
        }
        return try await client.rpc(
            "open_order",
            params: Params(p_table_id: tableId, p_covers: covers, p_waiter_id: waiterId)
        ).execute().value
    }

    public func addLines(orderId: UUID, _ lines: [NewOrderLine]) async throws {
        struct Row: Encodable {
            let order_id: UUID
            let menu_item_id: UUID
            let quantity: Int
            let variants: [OrderVariant]
            let note: String?
            let course: Int
        }
        let rows = lines.map {
            Row(order_id: orderId, menu_item_id: $0.menuItemId,
                quantity: $0.quantity, variants: $0.variants,
                note: $0.note, course: $0.course)
        }
        guard !rows.isEmpty else { return }
        _ = try await client.from("order_lines").insert(rows).execute()
    }

    public func lines(orderId: UUID) async throws -> [OrderLine] {
        try await client.from("order_lines").select()
            .eq("order_id", value: orderId)
            .order("course").order("created_at").execute().value
    }

    public func closeOrder(_ orderId: UUID) async throws {
        struct Patch: Encodable { let status: String; let closed_at: String }
        _ = try await client.from("orders")
            .update(Patch(status: "chiuso", closed_at: ISO8601DateFormatter().string(from: Date())))
            .eq("id", value: orderId).execute()
    }
}
```

- [ ] **Step 6: Verifica GREEN**

Run:

```bash
cd Packages/EMCore
EM_IT=1 swift test --filter OrderRepositoryIntegrationTests
```

Expected: PASS (4 test).

- [ ] **Step 7: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): contratti e repository sala e comande

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


### Task 3: FloorPlanManager — mappa sala con stato tavoli

**Files:**
- Create: `Packages/FloorPlanManager/Package.swift`
- Create: `Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanModel.swift`
- Create: `Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanView.swift`
- Create: `Packages/FloorPlanManager/Tests/FloorPlanManagerTests/FloorPlanModelTests.swift`

**Interfaces:**
- Consumes: `TableRepository`, `Room`, `TableStatus`, `EMTheme`.
- Produces: `FloorPlanModel` e `FloorPlanView(model:onSelectTable:)`.
- Constraint: non importa `OrderTaking`.

- [ ] **Step 1: Crea il package**

`Packages/FloorPlanManager/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FloorPlanManager",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FloorPlanManager", targets: ["FloorPlanManager"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "FloorPlanManager", dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "FloorPlanManagerTests", dependencies: ["FloorPlanManager"]),
    ]
)
```

- [ ] **Step 2: Scrivi i test che falliscono**

`Packages/FloorPlanManager/Tests/FloorPlanManagerTests/FloorPlanModelTests.swift`:

```swift
import Foundation
import Testing
import EMCore
@testable import FloorPlanManager

func table(_ name: String, room: UUID, occupied: Bool) -> TableStatus {
    TableStatus(
        tableId: UUID(), roomId: room, name: name, seats: 4,
        posX: 0, posY: 0, shape: "square",
        orderId: occupied ? UUID() : nil,
        covers: occupied ? 2 : nil,
        openedAt: occupied ? Date() : nil,
        occupied: occupied
    )
}

@MainActor @Test func groupsTablesByRoom() {
    let sala = UUID(), dehors = UUID()
    let model = FloorPlanModel()
    model.apply(
        rooms: [Room(id: sala, name: "Sala", sort: 0),
                Room(id: dehors, name: "Dehors", sort: 1)],
        tables: [table("1", room: sala, occupied: false),
                 table("2", room: sala, occupied: true),
                 table("D1", room: dehors, occupied: false)]
    )
    #expect(model.tables(in: sala).map(\.name) == ["1", "2"])
    #expect(model.tables(in: dehors).map(\.name) == ["D1"])
}

@MainActor @Test func selectsFirstRoomAndRepairsStaleSelection() {
    let sala = Room(id: UUID(), name: "Sala", sort: 0)
    let dehors = Room(id: UUID(), name: "Dehors", sort: 1)
    let model = FloorPlanModel()
    model.apply(rooms: [sala, dehors], tables: [])
    #expect(model.selectedRoom == sala)
    model.selectedRoom = dehors
    model.apply(rooms: [sala], tables: [])
    #expect(model.selectedRoom == sala)
}

@MainActor @Test func countsOccupiedTables() {
    let sala = UUID()
    let model = FloorPlanModel()
    model.apply(
        rooms: [Room(id: sala, name: "Sala", sort: 0)],
        tables: [table("1", room: sala, occupied: false),
                 table("2", room: sala, occupied: true),
                 table("3", room: sala, occupied: true)]
    )
    #expect(model.occupiedCount(in: sala) == 2)
}

@MainActor @Test func emptyRoomsLeaveNoSelection() {
    let model = FloorPlanModel()
    model.apply(rooms: [], tables: [])
    #expect(model.selectedRoom == nil)
    #expect(model.tables(in: UUID()).isEmpty)
}
```

- [ ] **Step 3: Verifica RED**

Run: `cd Packages/FloorPlanManager && swift test`

Expected: FAIL con `cannot find 'FloorPlanModel' in scope`.

- [ ] **Step 4: Implementa il modello**

`Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanModel.swift`:

```swift
import Foundation
import Observation
import EMCore

@Observable
@MainActor
public final class FloorPlanModel {
    public private(set) var rooms: [Room] = []
    public private(set) var allTables: [TableStatus] = []
    public var selectedRoom: Room?
    public var lastError: String?

    public init() {}

    public func apply(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        allTables = tables
        if selectedRoom == nil || !rooms.contains(where: { $0.id == selectedRoom?.id }) {
            selectedRoom = rooms.first
        }
    }

    public func load(using repository: TableRepository) async {
        do {
            async let loadedRooms = repository.rooms()
            async let loadedTables = repository.tableStatus()
            apply(rooms: try await loadedRooms, tables: try await loadedTables)
            lastError = nil
        } catch {
            lastError = "Sala non aggiornata: \(error.localizedDescription)"
        }
    }

    public func tables(in roomId: UUID) -> [TableStatus] {
        allTables.filter { $0.roomId == roomId }
    }

    public func occupiedCount(in roomId: UUID) -> Int {
        tables(in: roomId).count(where: \.occupied)
    }
}
```

- [ ] **Step 5: Implementa la vista**

`Packages/FloorPlanManager/Sources/FloorPlanManager/FloorPlanView.swift`:

```swift
import SwiftUI
import EMCore
import EMDesignSystem

public struct FloorPlanView: View {
    let model: FloorPlanModel
    let onSelectTable: (TableStatus) -> Void

    public init(model: FloorPlanModel,
                onSelectTable: @escaping (TableStatus) -> Void) {
        self.model = model
        self.onSelectTable = onSelectTable
    }

    public var body: some View {
        VStack(spacing: 12) {
            if model.rooms.count > 1 {
                Picker("Sala", selection: Binding(
                    get: { model.selectedRoom?.id },
                    set: { id in model.selectedRoom = model.rooms.first { $0.id == id } }
                )) {
                    ForEach(model.rooms) { room in
                        Text(room.name).tag(Optional(room.id))
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }

            if let room = model.selectedRoom {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(model.tables(in: room.id)) { table in
                            Button { onSelectTable(table) } label: { tile(table) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                Text("\(model.occupiedCount(in: room.id)) occupati su \(model.tables(in: room.id).count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("Nessuna sala configurata",
                                       systemImage: "square.grid.2x2")
            }

            if let error = model.lastError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal)
            }
        }
    }

    private func tile(_ table: TableStatus) -> some View {
        VStack(spacing: 6) {
            Text(table.name).font(.title2.bold())
            Text("\(table.seats) posti").font(.caption)
            if table.occupied {
                Label("\(table.covers ?? 0) coperti", systemImage: "person.2.fill")
                    .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(table.occupied ? Color.orange.opacity(0.25) : Color.green.opacity(0.18))
        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(table.occupied ? Color.orange : Color.green, lineWidth: 2)
        }
    }
}
```

- [ ] **Step 6: Verifica GREEN e dipendenze**

Run:

```bash
cd Packages/FloorPlanManager
swift test
if rg -n 'import OrderTaking' Sources; then exit 1; fi
```

Expected: PASS (4 test), nessun import vietato.

- [ ] **Step 7: Commit**

```bash
git add Packages/FloorPlanManager
git commit -m "feat(sala): mappa sala con stato tavoli

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


### Task 4: OrderTaking — bozza con varianti, note e portate

**Files:**
- Create: `Packages/OrderTaking/Package.swift`
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`
- Create: `Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`

**Interfaces:**
- Consumes: `MenuItem`, `OrderVariant`, `NewOrderLine`, `Money`.
- Produces: `OrderDraft`, `DraftLine`, totale con delta variante, fusione semantica, `newLines()`.
- Constraint: non importa `FloorPlanManager`.

- [ ] **Step 1: Crea il package**

`Packages/OrderTaking/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OrderTaking",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "OrderTaking", targets: ["OrderTaking"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
        .package(path: "../EMHardwareKit"),
    ],
    targets: [
        .target(name: "OrderTaking",
                dependencies: ["EMCore", "EMDesignSystem", "EMHardwareKit"]),
        .testTarget(name: "OrderTakingTests", dependencies: ["OrderTaking"]),
    ]
)
```

- [ ] **Step 2: Scrivi i test che falliscono**

`Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`:

```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking

func item(_ name: String, _ cents: Int, _ department: String,
          variants: [MenuItem.Variant] = []) -> MenuItem {
    MenuItem(id: UUID(), categoryId: UUID(), name: name, priceCents: cents,
             vatRate: 10, department: department, variants: variants,
             allergens: [], soldOut: false, sort: 0)
}

let bufala = MenuItem.Variant(name: "Bufala", priceDeltaCents: 250)
let noBasil = MenuItem.Variant(name: "Senza basilico", priceDeltaCents: 0)

@MainActor @Test func totalIncludesVariantDeltas() {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2,
              variants: [bufala])
    draft.add(item("Caffè", 120, "bar"), quantity: 1)
    #expect(draft.total == Money(cents: 2220))
}

@MainActor @Test func differentVariantsStaySeparate() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, variants: [bufala])
    draft.add(pizza, variants: [])
    #expect(draft.items.count == 2)
}

@MainActor @Test func sameSelectionMergesRegardlessOfVariantOrder() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, quantity: 1, variants: [bufala, noBasil])
    draft.add(pizza, quantity: 2, variants: [noBasil, bufala])
    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == 3)
}

@MainActor @Test func differentNotesStaySeparate() {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, note: "ben cotta")
    draft.add(pizza, note: nil)
    #expect(draft.items.count == 2)
}

@MainActor @Test func changingQuantityToZeroRemovesLine() throws {
    let draft = OrderDraft()
    draft.add(item("Caffè", 120, "bar"), quantity: 2)
    let line = try #require(draft.items.first)
    draft.changeQuantity(line.id, to: 0)
    #expect(draft.isEmpty)
}

@MainActor @Test func newLinesContainOnlyDatabaseInputs() throws {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza, quantity: 2, variants: [bufala],
              note: "ben cotta", course: 2)
    let line = try #require(draft.newLines().first)
    #expect(line == NewOrderLine(
        menuItemId: pizza.id,
        quantity: 2,
        variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)],
        note: "ben cotta",
        course: 2
    ))
}

@MainActor @Test func clearEmptiesDraft() {
    let draft = OrderDraft()
    draft.add(item("Caffè", 120, "bar"))
    draft.clear()
    #expect(draft.isEmpty)
    #expect(draft.total == .zero)
}
```

- [ ] **Step 3: Verifica RED**

Run: `cd Packages/OrderTaking && swift test`

Expected: FAIL con `cannot find 'OrderDraft' in scope`.

- [ ] **Step 4: Implementa la bozza**

`Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`:

```swift
import Foundation
import Observation
import EMCore
import EMHardwareKit

@Observable
@MainActor
public final class OrderDraft {
    public private(set) var items: [DraftLine] = []

    public init() {}

    public struct DraftLine: Identifiable, Sendable, Equatable {
        public let id: UUID
        public let menuItemId: UUID
        public let name: String
        public let unitPriceCents: Int
        public let department: String
        public var quantity: Int
        public let variants: [OrderVariant]
        public let note: String?
        public let course: Int

        public var total: Money { Money(cents: unitPriceCents * quantity) }
    }

    public var total: Money {
        items.reduce(.zero) { $0 + $1.total }
    }

    public var isEmpty: Bool { items.isEmpty }

    public func add(_ item: MenuItem, quantity: Int = 1,
                    variants: [MenuItem.Variant] = [], note: String? = nil,
                    course: Int = 1) {
        guard quantity > 0, course > 0 else { return }
        let selected = variants
            .map { OrderVariant(name: $0.name, priceDeltaCents: $0.priceDeltaCents) }
            .sorted { ($0.name, $0.priceDeltaCents) < ($1.name, $1.priceDeltaCents) }
        var finalPrice = item.priceCents
        for variant in selected {
            let (next, overflow) = finalPrice.addingReportingOverflow(variant.priceDeltaCents)
            guard !overflow else { return }
            finalPrice = next
        }
        guard finalPrice >= 0 else { return }
        let normalizedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let line = DraftLine(
            id: UUID(), menuItemId: item.id, name: item.name,
            unitPriceCents: finalPrice, department: item.department,
            quantity: quantity, variants: selected,
            note: normalizedNote?.isEmpty == true ? nil : normalizedNote,
            course: course
        )
        if let index = items.firstIndex(where: {
            $0.menuItemId == line.menuItemId && $0.variants == line.variants
                && $0.note == line.note && $0.course == line.course
        }) {
            items[index].quantity += quantity
        } else {
            items.append(line)
        }
    }

    public func remove(_ id: DraftLine.ID) {
        items.removeAll { $0.id == id }
    }

    public func changeQuantity(_ id: DraftLine.ID, to quantity: Int) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if quantity <= 0 {
            items.remove(at: index)
        } else {
            items[index].quantity = quantity
        }
    }

    public func clear() { items.removeAll() }

    public func newLines() -> [NewOrderLine] {
        items.map {
            NewOrderLine(menuItemId: $0.menuItemId, quantity: $0.quantity,
                         variants: $0.variants, note: $0.note, course: $0.course)
        }
    }
}
```

- [ ] **Step 5: Verifica GREEN e dipendenze**

Run:

```bash
cd Packages/OrderTaking
swift test
if rg -n 'import FloorPlanManager' Sources; then exit 1; fi
```

Expected: PASS (7 test), nessun import vietato.

- [ ] **Step 6: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): bozza con varianti e prezzo finale

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


### Task 5: OrderTaking — stampa per reparto e invio database-first

**Files:**
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderPrintBuilder.swift`
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderSubmissionService.swift`
- Create: `Packages/OrderTaking/Tests/OrderTakingTests/OrderPrintBuilderTests.swift`
- Create: `Packages/OrderTaking/Tests/OrderTakingTests/OrderSubmissionServiceTests.swift`

**Interfaces:**
- Produces: `OrderPrintBuilder.jobs(...) -> [String: PrintJob]` con intestazioni portata.
- Produces: `OrderSubmissionDependencies`, `OrderSubmissionService.send(...)`, `OrderSubmissionOutcome`.
- Guarantee: `openOrder` e `addLines` finiscono prima di `draft.clear()` e prima della prima stampa.

- [ ] **Step 1: Scrivi i test stampa che falliscono**

`Packages/OrderTaking/Tests/OrderTakingTests/OrderPrintBuilderTests.swift`:

```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking

@MainActor
func mixedDepartmentDraft() -> [OrderDraft.DraftLine] {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2,
              variants: [noBasil], course: 1)
    draft.add(item("Diavola", 1000, "pizzeria"), quantity: 1, course: 2)
    draft.add(item("Caffè", 120, "bar"), quantity: 3,
              note: "decaffeinato", course: 3)
    return draft.items
}

@MainActor @Test func buildsOneJobPerDepartment() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    #expect(Set(jobs.keys) == ["pizzeria", "bar"])
}

@MainActor @Test func eachJobContainsOnlyItsDepartment() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let texts = try #require(jobs["pizzeria"]).lines.map(\.text)
    #expect(texts.contains { $0.contains("Margherita") })
    #expect(texts.contains { $0.contains("Diavola") })
    #expect(!texts.contains { $0.contains("Caffè") })
}

@MainActor @Test func headerContainsTableWaiterAndTime() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let bar = try #require(jobs["bar"])
    #expect(bar.title == "TAVOLO 12")
    #expect(bar.subtitle == "Mario · 20:14")
}

@MainActor @Test func variantsAndNotesAreIndented() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let pizza = try #require(jobs["pizzeria"])
    #expect(try #require(pizza.lines.first { $0.text == "Senza basilico" }).indented)
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "decaffeinato" }).indented)
}

@MainActor @Test func quantityTravelsWithDishLine() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let bar = try #require(jobs["bar"])
    #expect(try #require(bar.lines.first { $0.text == "Caffè" }).quantity == 3)
}

@MainActor @Test func courseHeadingsRemainVisible() throws {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: mixedDepartmentDraft())
    let pizza = try #require(jobs["pizzeria"])
    #expect(pizza.lines.map(\.text).contains("1ª PORTATA"))
    #expect(pizza.lines.map(\.text).contains("2ª PORTATA"))
    let bar = try #require(jobs["bar"])
    #expect(bar.lines.map(\.text).contains("DESSERT"))
}

@MainActor @Test func noLinesMeansNoJobs() {
    #expect(OrderPrintBuilder.jobs(tableName: "1", waiter: "X",
                                   time: "10:00", lines: []).isEmpty)
}
```

- [ ] **Step 2: Scrivi i test invio che falliscono**

`Packages/OrderTaking/Tests/OrderTakingTests/OrderSubmissionServiceTests.swift`:

```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking

actor SubmissionRecorder {
    private var events: [String] = []
    func append(_ event: String) { events.append(event) }
    func snapshot() -> [String] { events }
}

enum SubmissionStubError: Error, Equatable {
    case database
    case printer
}

@MainActor
func submissionDraft() -> OrderDraft {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), variants: [bufala])
    return draft
}

@MainActor @Test func databaseFailureKeepsDraftAndNeverPrints() async {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            throw SubmissionStubError.database
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { _, _ in await recorder.append("print") }
    ))

    await #expect(throws: SubmissionStubError.database) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot() == ["open"])
}

@MainActor @Test func draftIsClearedOnlyAfterPersistenceAndBeforePrint() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let orderId = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            return orderId
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { department, _ in
            let empty = await MainActor.run { draft.isEmpty }
            await recorder.append("print:\(department):empty=\(empty)")
        }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderId)
    #expect(outcome.printFailures.isEmpty)
    #expect(await recorder.snapshot() == [
        "open", "add", "print:pizzeria:empty=true"
    ])
}

@MainActor @Test func printFailureReturnsSavedOutcome() async throws {
    let draft = submissionDraft()
    let orderId = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in orderId },
        addLines: { _, _ in },
        print: { _, _ in throw SubmissionStubError.printer }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderId)
    #expect(outcome.printFailures.map(\.department) == ["pizzeria"])
    #expect(draft.isEmpty)
}
```

- [ ] **Step 3: Verifica RED**

Run:

```bash
cd Packages/OrderTaking
swift test --filter OrderPrintBuilderTests
swift test --filter OrderSubmissionServiceTests
```

Expected: entrambi FAIL perché i tipi non esistono.

- [ ] **Step 4: Implementa il builder di stampa**

`Packages/OrderTaking/Sources/OrderTaking/OrderPrintBuilder.swift`:

```swift
import Foundation
import EMHardwareKit

public enum OrderPrintBuilder {
    public static func jobs(tableName: String, waiter: String, time: String,
                            lines: [OrderDraft.DraftLine]) -> [String: PrintJob] {
        Dictionary(grouping: lines, by: \.department).mapValues { departmentLines in
            var printed: [PrintJob.Line] = []
            let byCourse = Dictionary(grouping: departmentLines, by: \.course)
            for course in byCourse.keys.sorted() {
                printed.append(.init(text: courseTitle(course), emphasis: .big))
                for line in (byCourse[course] ?? []).sorted(by: { $0.name < $1.name }) {
                    printed.append(.init(text: line.name, quantity: line.quantity))
                    for variant in line.variants {
                        printed.append(.init(text: variant.name, indented: true))
                    }
                    if let note = line.note {
                        printed.append(.init(text: note, indented: true))
                    }
                }
            }
            return PrintJob(title: "TAVOLO \(tableName)",
                            subtitle: "\(waiter) · \(time)", lines: printed)
        }
    }

    private static func courseTitle(_ course: Int) -> String {
        switch course {
        case 1: "1ª PORTATA"
        case 2: "2ª PORTATA"
        case 3: "DESSERT"
        default: "PORTATA \(course)"
        }
    }
}
```

- [ ] **Step 5: Implementa il servizio database-first**

`Packages/OrderTaking/Sources/OrderTaking/OrderSubmissionService.swift`:

```swift
import Foundation
import EMCore
import EMHardwareKit

public struct OrderSubmissionDependencies: Sendable {
    public let openOrder: @Sendable (UUID, Int, UUID?) async throws -> UUID
    public let addLines: @Sendable (UUID, [NewOrderLine]) async throws -> Void
    public let print: @Sendable (String, PrintJob) async throws -> Void

    public init(
        openOrder: @escaping @Sendable (UUID, Int, UUID?) async throws -> UUID,
        addLines: @escaping @Sendable (UUID, [NewOrderLine]) async throws -> Void,
        print: @escaping @Sendable (String, PrintJob) async throws -> Void
    ) {
        self.openOrder = openOrder
        self.addLines = addLines
        self.print = print
    }

    public static func live(orders: OrderRepository,
                            registry: HardwareRegistry) -> Self {
        Self(
            openOrder: { tableId, covers, waiterId in
                try await orders.openOrder(tableId: tableId, covers: covers,
                                           waiterId: waiterId)
            },
            addLines: { orderId, lines in
                try await orders.addLines(orderId: orderId, lines)
            },
            print: { department, job in
                let printer = try await registry.receiptPrinter(department: department)
                try await printer.print(job)
            }
        )
    }
}

public struct OrderPrintFailure: Sendable, Equatable {
    public let department: String
    public let message: String
}

public struct OrderSubmissionOutcome: Sendable, Equatable {
    public let orderId: UUID
    public let printFailures: [OrderPrintFailure]
}

public struct OrderSubmissionService: Sendable {
    private let dependencies: OrderSubmissionDependencies

    public init(dependencies: OrderSubmissionDependencies) {
        self.dependencies = dependencies
    }

    @MainActor
    public func send(draft: OrderDraft, tableId: UUID, tableName: String,
                     covers: Int, waiterId: UUID?, waiterName: String,
                     time: String) async throws -> OrderSubmissionOutcome {
        let inputs = draft.newLines()
        let printableLines = draft.items
        let orderId = try await dependencies.openOrder(tableId, covers, waiterId)
        try await dependencies.addLines(orderId, inputs)

        let jobs = OrderPrintBuilder.jobs(tableName: tableName, waiter: waiterName,
                                          time: time, lines: printableLines)
        draft.clear()

        var failures: [OrderPrintFailure] = []
        for department in jobs.keys.sorted() {
            guard let job = jobs[department] else { continue }
            do {
                try await dependencies.print(department, job)
            } catch let error as HardwareError {
                failures.append(.init(department: department,
                                      message: error.displayMessage))
            } catch {
                failures.append(.init(department: department,
                                      message: error.localizedDescription))
            }
        }
        return OrderSubmissionOutcome(orderId: orderId, printFailures: failures)
    }
}
```

- [ ] **Step 6: Verifica GREEN**

Run: `cd Packages/OrderTaking && swift test`

Expected: PASS (28 test: 12 bozza, 7 stampa, 9 invio).

- [ ] **Step 7: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): invio database-first e stampa per reparto

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


### Task 6: OrderTaking — schermata con configurazione piatto

**Files:**
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderTakingView.swift`

**Interfaces:**
- Produces: `OrderTakingView(tableName:categories:items:draft:isSending:onSend:)`.
- UI contract: quantità, varianti con delta, nota e portata sono selezionabili prima di aggiungere la riga.
- Constraint: nessuna rete nella view; tutta la logica verificabile resta in `OrderDraft`/`OrderSubmissionService`.

- [ ] **Step 1: Implementa la view di configurazione e presa comanda**

`Packages/OrderTaking/Sources/OrderTaking/OrderTakingView.swift`:

```swift
import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

public struct OrderTakingView: View {
    let tableName: String
    let categories: [MenuCategory]
    let items: [MenuItem]
    let draft: OrderDraft
    let isSending: Bool
    let onSend: () -> Void

    @State private var selectedCategoryID: UUID?
    @State private var configuringItem: MenuItem?

    public init(tableName: String, categories: [MenuCategory], items: [MenuItem],
                draft: OrderDraft, isSending: Bool,
                onSend: @escaping () -> Void) {
        self.tableName = tableName
        self.categories = categories
        self.items = items
        self.draft = draft
        self.isSending = isSending
        self.onSend = onSend
    }

    public var body: some View {
        HStack(spacing: 0) {
            categoryColumn
            Divider()
            dishGrid
            Divider()
            summaryColumn.frame(width: 320)
        }
        .navigationTitle("Tavolo \(tableName)")
        .onAppear { selectedCategoryID = selectedCategoryID ?? categories.first?.id }
        .sheet(item: $configuringItem) { item in
            DishConfigurationView(item: item) { quantity, variants, note, course in
                draft.add(item, quantity: quantity, variants: variants,
                          note: note, course: course)
            }
        }
    }

    private var categoryColumn: some View {
        List(categories, selection: $selectedCategoryID) { category in
            Text(category.name).font(.title3).tag(category.id)
        }
        .frame(width: 200)
    }

    private var dishGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
                      spacing: 12) {
                ForEach(items.filter { $0.categoryId == selectedCategoryID }) { item in
                    Button { configuringItem = item } label: {
                        VStack(spacing: 4) {
                            Text(item.name).font(.headline).multilineTextAlignment(.center)
                            Text(Money(cents: item.priceCents).formatted()).font(.caption)
                            if !item.variants.isEmpty {
                                Text("\(item.variants.count) varianti")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if !item.allergens.isEmpty {
                                Text(item.allergens.joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 90)
                        .background(Color.secondary.opacity(item.soldOut ? 0.05 : 0.12))
                        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(item.soldOut || isSending)
                    .opacity(item.soldOut ? 0.4 : 1)
                }
            }
            .padding()
        }
    }

    private var summaryColumn: some View {
        VStack(spacing: 0) {
            List {
                ForEach(draft.items) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Button { draft.changeQuantity(line.id, to: line.quantity - 1) } label: {
                                Image(systemName: "minus.circle")
                            }
                            Text("\(line.quantity) × \(line.name)")
                            Button { draft.changeQuantity(line.id, to: line.quantity + 1) } label: {
                                Image(systemName: "plus.circle")
                            }
                            Spacer()
                            Text(line.total.formatted())
                        }
                        ForEach(line.variants, id: \.self) { variant in
                            Text("  \(variant.name)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let note = line.note {
                            Text("  \(note)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("portata \(line.course)")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                    .swipeActions {
                        Button("Togli", role: .destructive) { draft.remove(line.id) }
                    }
                }
            }

            HStack {
                Text("Totale").font(.headline)
                Spacer()
                Text(draft.total.formatted()).font(.headline)
            }
            .padding(.horizontal)

            if isSending {
                ProgressView("Invio comanda…").padding()
            } else {
                EMButton("Invia comanda", action: onSend)
                    .disabled(draft.isEmpty)
                    .padding()
            }
        }
    }
}

private struct DishConfigurationView: View {
    let item: MenuItem
    let onAdd: (Int, [MenuItem.Variant], String?, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var selectedVariantNames: Set<String> = []
    @State private var note = ""
    @State private var course = 1

    var body: some View {
        NavigationStack {
            Form {
                Section("Quantità") {
                    Stepper("\(quantity)", value: $quantity, in: 1...99)
                }
                if !item.variants.isEmpty {
                    Section("Varianti") {
                        ForEach(item.variants, id: \.name) { variant in
                            Toggle(isOn: Binding(
                                get: { selectedVariantNames.contains(variant.name) },
                                set: { selected in
                                    if selected {
                                        selectedVariantNames.insert(variant.name)
                                    } else {
                                        selectedVariantNames.remove(variant.name)
                                    }
                                }
                            )) {
                                HStack {
                                    Text(variant.name)
                                    Spacer()
                                    if variant.priceDeltaCents != 0 {
                                        Text("+\(Money(cents: variant.priceDeltaCents).formatted())")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                Section("Portata") {
                    Picker("Portata", selection: $course) {
                        Text("1ª").tag(1)
                        Text("2ª").tag(2)
                        Text("Dessert").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Nota") {
                    TextField("Es. ben cotta", text: $note, axis: .vertical)
                }
            }
            .navigationTitle(item.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aggiungi") {
                        let variants = item.variants.filter {
                            selectedVariantNames.contains($0.name)
                        }
                        onAdd(quantity, variants, note, course)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
```

- [ ] **Step 2: Verifica compilazione e regressioni**

Run:

```bash
cd Packages/OrderTaking
swift build
swift test
```

Expected: build senza errori, 34 test PASS.

- [ ] **Step 3: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): configurazione varianti note e portate

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


### Task 7: Composizione app — sala, invio e stampanti

**Files:**
- Create: `App/SalaFlowModel.swift`
- Create: `App/SalaHomeView.swift`
- Create: `AppTests/SalaFlowModelTests.swift`
- Modify: `App/RootView.swift`
- Modify: `project.yml`
- Modify (generated): `EasyManager.xcodeproj`

**Interfaces:**
- Consumes: `FloorPlanManager`, `OrderTaking`, `HardwareComposer`, `DeviceRepository`.
- Produces: home sala con mappa → comanda → salvataggio → stampa.
- Guarantee: un errore DB mantiene la bozza e la navigazione; un errore stampa torna alla mappa col tavolo occupato e messaggio esplicito.

- [ ] **Step 1: Collega i package in XcodeGen**

In `project.yml`, sotto `packages:` aggiungi:

```yaml
  FloorPlanManager:
    path: Packages/FloorPlanManager
  OrderTaking:
    path: Packages/OrderTaking
```

Fra le dipendenze del target `EasyManager` aggiungi:

```yaml
      - package: FloorPlanManager
      - package: OrderTaking
```

Aggiungi inoltre il target unit test iOS `EasyManagerTests`, con sorgenti in
`AppTests`, dipendenza dal target `EasyManager` e Info.plist generato.

- [ ] **Step 2: Implementa il modello di flusso**

`App/SalaFlowModel.swift`:

> Correzione al piano: il modello contiene stato e decisioni non visuali e va
> sviluppato RED → GREEN. Usa una sola `Dependencies` minimale con closure per
> caricare menu/dispositivi, costruire un vero `OrderSubmissionService`, fornire
> data e fuso orario. La factory `.live` riceve i repository Supabase concreti e
> il builder del `HardwareRegistry`; i test usano closure locali e non toccano
> rete o hardware. `OrderSubmissionService` resta l'unico proprietario di
> salvataggio-before-print e mutazioni della bozza. Il seguente sketch originale
> è storico e non va implementato letteralmente.

```swift
import Foundation
import Observation
import EMCore
import EMHardwareKit
import OrderTaking

@Observable
@MainActor
final class SalaFlowModel {
    private(set) var categories: [MenuCategory] = []
    private(set) var items: [MenuItem] = []
    private(set) var devices: [DeviceRow] = []
    private(set) var sending = false
    var lastError: String?
    var lastMessage: String?

    let client: SupabaseClient
    let staff: Staff

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
    }

    func load() async {
        do {
            let menu = MenuRepository(client: client)
            async let loadedCategories = menu.categories()
            async let loadedItems = menu.items()
            async let loadedDevices = DeviceRepository(client: client).devices()
            categories = try await loadedCategories
            items = try await loadedItems
            devices = try await loadedDevices
        } catch {
            lastError = "Dati sala non caricati: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func send(draft: OrderDraft, table: TableStatus) async -> Bool {
        guard !sending, !draft.isEmpty else { return false }
        sending = true
        lastError = nil
        lastMessage = nil
        defer { sending = false }

        let registry = await HardwareComposer.buildRegistry(from: devices)
        let service = OrderSubmissionService(dependencies: .live(
            orders: OrderRepository(client: client), registry: registry
        ))
        do {
            let outcome = try await service.send(
                draft: draft,
                tableId: table.tableId,
                tableName: table.name,
                covers: table.covers ?? table.seats,
                waiterId: staff.id,
                waiterName: staff.name,
                time: Self.hhmm(Date())
            )
            if outcome.printFailures.isEmpty {
                lastMessage = "Comanda inviata."
            } else {
                lastError = "Comanda salvata, ma stampa fallita — "
                    + outcome.printFailures
                        .map { "\($0.department): \($0.message)" }
                        .joined(separator: "; ")
            }
            return true
        } catch {
            lastError = "Comanda NON inviata: \(error.localizedDescription)"
            return false
        }
    }

    static func hhmm(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
```

- [ ] **Step 3: Implementa la home sala**

`App/SalaHomeView.swift`:

```swift
import SwiftUI
import EMCore
import FloorPlanManager
import OrderTaking

struct SalaHomeView: View {
    let client: SupabaseClient
    let staff: Staff

    @State private var floor = FloorPlanModel()
    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    @State private var selected: TableStatus?

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
        _flow = State(initialValue: SalaFlowModel(client: client, staff: staff))
    }

    var body: some View {
        FloorPlanView(model: floor) { table in
            draft.clear()
            selected = table
        }
        .navigationTitle("Sala")
        .navigationDestination(item: $selected) { table in
            OrderTakingView(
                tableName: table.name,
                categories: flow.categories,
                items: flow.items,
                draft: draft,
                isSending: flow.sending
            ) {
                Task {
                    let saved = await flow.send(draft: draft, table: table)
                    await floor.load(using: TableRepository(client: client))
                    if saved { selected = nil }
                }
            }
            .overlay(alignment: .bottom) { banner }
        }
        .overlay(alignment: .bottom) { banner }
        .task {
            await floor.load(using: TableRepository(client: client))
            await flow.load()
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let error = flow.lastError {
            Text(error)
                .padding().background(.red.opacity(0.85)).foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10)).padding()
        } else if let message = flow.lastMessage {
            Text(message)
                .padding().background(.green.opacity(0.85)).foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 10)).padding()
        }
    }
}
```

- [ ] **Step 4: Collega la home di sala**

In `App/RootView.swift`, dentro il `VStack` di `roleHome(station:staff:)`, prima del blocco admin aggiungi:

```swift
if station.role == .sala {
    NavigationLink("Apri sala") {
        SalaHomeView(client: model.client, staff: staff)
    }
}
```

- [ ] **Step 5: Verifica completa automatica**

Run:

```bash
cd /Users/zens/.codex/worktrees/plan-3-sala-comande/easymanager
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M4),OS=18.0' \
  -only-testing:EasyManagerTests test
EM_IT=1 ./scripts/verify.sh
```

I test app devono provare: successo (`true` + messaggio), errore stampa
(`true` + messaggio esplicito), errore DB (`false`, bozza/navigazione mantenute),
guardia `sending`, bozza vuota, caricamento e formattazione oraria deterministica.
Expected: otto test app verdi e `VERIFY OK`, inclusi sei package,
`BUILD SUCCEEDED`, `DB OK` e test di integrazione.

- [ ] **Step 6: Verifica end-to-end sul simulatore e DB**

Sul simulatore `iPad Pro 11-inch (M4)`:

1. login `sala1@dev.local` / `dev-password`, PIN `1111`;
2. apri Sala, tavolo 1;
3. configura Margherita ×1 con `Bufala`, nota `ben cotta`, portata 2;
4. invia;
5. atteso: messaggio `Comanda salvata, ma stampa fallita`, perché gli IP seed non esistono;
6. atteso: ritorno alla mappa e tavolo 1 arancione.

Poi:

```bash
docker exec -i supabase_db_easymanager psql -U postgres -d postgres -c \
  "select item_name, quantity, unit_price_cents, department, variants, course, status
     from order_lines order by created_at desc limit 1"
```

Expected: `Margherita`, quantità `1`, prezzo `1050`, reparto `pizzeria`, variante `Bufala`, portata `2`, stato `inviata`.

- [ ] **Step 7: Commit**

```bash
git add App project.yml EasyManager.xcodeproj
git commit -m "feat(app): flusso sala database-first con stampa per reparto

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---


## Completion checklist

- [ ] Ogni Task 1–7 ha commit e review task-scoped pulita.
- [ ] Nessun feature package importa l'altro.
- [ ] Il client non invia nome/prezzo/reparto in `NewOrderLine`.
- [ ] Concorrenza `open_order`, snapshot variante e privilegi colonna sono provati.
- [ ] Database failure e printer failure sono provati separatamente.
- [ ] `EM_IT=1 ./scripts/verify.sh` termina con `VERIFY OK`.
- [ ] Flusso simulatore e riga DB corrispondono ai valori sopra.
- [ ] Review finale dell'intero branch senza Critical/Important aperti.
