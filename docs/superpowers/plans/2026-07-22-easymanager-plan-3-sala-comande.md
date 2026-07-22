# easymanager Piano 3 — Sala e comande

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Il cameriere apre un tavolo dalla mappa della sala, compone la comanda con varianti e portate, la invia — e la comanda arriva sia in cucina (via cloud, per il Piano 4) sia sulla carta della stampante del reparto giusto.

**Architecture:** Due package feature indipendenti che non si importano tra loro (spec §4): `FloorPlanManager` (mappa sala, stato tavoli) e `OrderTaking` (composizione e invio comanda). Comunicano solo attraverso i dati di `EMCore`, dove vivono i repository. L'app li compone. Il routing di stampa vive in `OrderTaking` (che conosce `EMHardwareKit`, infrastruttura non-feature) e viene collegato al registry concreto dall'app.

**Tech Stack:** Swift 6 strict concurrency, SwiftUI, Swift Testing, Supabase (Postgres + Realtime), `EMHardwareKit`/`EMEpsonEPOS` dal Piano 2.

## Global Constraints

- iOS **17.0** minimo; app universale iPhone/iPad. `swift-tools-version: 6.0`, `.iOS(.v17)` + `.macOS(.v14)` in ogni package.
- I **feature package non si importano tra loro**: `FloorPlanManager` e `OrderTaking` dipendono solo da `EMCore`, `EMDesignSystem` e (per OrderTaking) `EMHardwareKit`. Mai l'uno dall'altro.
- L'unica dipendenza esterna resta `supabase-swift`, solo in `EMCore`.
- **Il denaro è in centesimi interi** (`Money` di EMHardwareKit, oppure `Int` in Postgres). Mai `Double`.
- Identificatori Postgres snake_case; un solo ristorante, nessuna colonna di tenant.
- Sicurezza come nel Piano 1: RLS su ogni tabella, letture aperte alle postazioni autenticate, scritture strutturali (sale, tavoli) solo `admin`; `revoke truncate, trigger, references ... from anon, authenticated`.
- Ogni commit termina con: `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`
- Directory: `/Users/zens/easymanager`, branch `feat/plan-3-sala-comande`, mai `main`.

**Stato di partenza:** `main` contiene i Piani 1 e 2. Package esistenti: `EMCore` (client Supabase, repository menù/staff/postazione/dispositivi, coda offline, RealtimeObserver), `EMDesignSystem` (`EMButton`, `PinPadView`), `EMHardwareKit` (protocolli, `Money`, `PrintJob`, `HardwareRegistry`), `EMEpsonEPOS` (driver). L'app ha shell postazione + PIN + home per ruolo + pannello hardware admin. `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`.

---

### Task 1: Schema sala e comande

**Files:**
- Create: `supabase/migrations/00003_orders.sql`
- Modify: `supabase/seed.sql` (sale, tavoli e uno staff di riferimento in fondo)
- Modify: `scripts/check_db.sh` (controlli su tavoli e sul prezzo congelato)

**Interfaces:**
- Produces: tabelle `rooms`, `tables`, `orders`, `order_lines`; RPC `open_order(p_table_id, p_covers, p_waiter_id) -> uuid`; vista `table_status`.

- [ ] **Step 1: Scrivi la migrazione**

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
  -- Un tavolo non puo' avere due comande aperte insieme: due conti paralleli
  -- sullo stesso tavolo sono il modo piu' rapido di perdere soldi.
  constraint sala_needs_table check (channel <> 'sala' or table_id is not null)
);

create unique index orders_one_open_per_table
  on orders (table_id) where status = 'aperto' and table_id is not null;

create table order_lines (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id) on delete cascade,
  menu_item_id uuid not null references menu_items (id),
  -- Nome, prezzo e reparto sono FOTOGRAFATI al momento dell'invio: se il
  -- titolare cambia il listino a meta' servizio, le comande gia' prese non
  -- devono cambiare importo sotto il naso del cliente.
  item_name text not null,
  unit_price_cents int not null check (unit_price_cents >= 0),
  department text not null,
  quantity int not null check (quantity > 0),
  variants jsonb not null default '[]'::jsonb,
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

grant select on rooms to authenticated;
grant select on tables to authenticated;
grant select, insert, update on orders to authenticated;
grant select, insert, update on order_lines to authenticated;
grant insert, update, delete on rooms to authenticated;
grant insert, update, delete on tables to authenticated;
revoke truncate, trigger, references on rooms, tables, orders, order_lines
  from anon, authenticated;

create policy read_rooms on rooms for select to authenticated using (true);
create policy read_tables on tables for select to authenticated using (true);
create policy read_orders on orders for select to authenticated using (true);
create policy read_order_lines on order_lines for select to authenticated using (true);

-- La pianta della sala la disegna solo il titolare.
create policy admin_write_rooms on rooms for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_tables on tables for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Le comande le scrivono sala e cassa; la cucina cambia solo lo stato righe.
create policy staff_write_orders on orders for insert to authenticated
  with check (station_role() in ('sala','cassa','admin'));
create policy staff_update_orders on orders for update to authenticated
  using (station_role() in ('sala','cassa','admin'));
create policy staff_write_lines on order_lines for insert to authenticated
  with check (station_role() in ('sala','cassa','admin'));
create policy staff_update_lines on order_lines for update to authenticated
  using (station_role() in ('sala','cassa','cucina','admin'));

-- Stato dei tavoli: derivato, non memorizzato. Un tavolo e' occupato se ha
-- una comanda aperta; memorizzarlo significherebbe tenerlo sincronizzato a mano.
create view table_status as
select t.id as table_id, t.room_id, t.name, t.seats, t.pos_x, t.pos_y, t.shape,
       o.id as order_id, o.covers, o.opened_at,
       (o.id is not null) as occupied
from tables t
left join orders o on o.table_id = t.id and o.status = 'aperto';

grant select on table_status to authenticated;

-- Apre una comanda restituendo l'id, oppure restituisce quella gia' aperta:
-- due camerieri che toccano lo stesso tavolo non devono creare due conti.
create or replace function open_order(p_table_id uuid, p_covers int, p_waiter_id uuid)
returns uuid language plpgsql security invoker
set search_path = public, pg_temp as $$
declare
  existing uuid;
  created uuid;
begin
  select id into existing from orders
   where table_id = p_table_id and status = 'aperto' limit 1;
  if existing is not null then
    return existing;
  end if;
  insert into orders (table_id, covers, waiter_id)
  values (p_table_id, p_covers, p_waiter_id)
  returning id into created;
  return created;
end;
$$;
revoke execute on function open_order from public, anon;
grant execute on function open_order to authenticated;

alter publication supabase_realtime add table order_lines;
alter publication supabase_realtime add table orders;
```

- [ ] **Step 2: Aggiungi sale e tavoli al seed**

In fondo a `supabase/seed.sql`:
```sql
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

- [ ] **Step 3: Estendi il check del DB**

Aggiungi a `scripts/check_db.sh`, nella forma già usata dal file (deve uscire non-zero se il valore differisce):
- `select count(*) from rooms` deve dare `2`
- `select count(*) from tables` deve dare `6`
- `select count(*) from table_status where occupied` deve dare `0`

- [ ] **Step 4: Applica e verifica i due vincoli che contano**

Run:
```bash
cd /Users/zens/easymanager && supabase db reset && ./scripts/check_db.sh
```
Expected: `DB OK`.

Poi prova che una seconda comanda aperta sullo stesso tavolo venga rifiutata:
```bash
DB=$(docker ps --filter name=supabase_db --format '{{.Names}}' | head -1)
docker exec -i "$DB" psql -U postgres -d postgres -c "
  insert into orders (table_id, covers) select id, 2 from tables where name='1';
  insert into orders (table_id, covers) select id, 4 from tables where name='1';"
```
Expected: la seconda insert fallisce con `duplicate key value violates unique constraint "orders_one_open_per_table"`.

Poi ripulisci: `docker exec -i "$DB" psql -U postgres -d postgres -c "delete from orders"`.

- [ ] **Step 5: Commit**

```bash
git add supabase scripts/check_db.sh
git commit -m "feat(db): schema sala e comande con prezzo congelato e un conto per tavolo

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: EMCore — modelli e repository di sala e comande

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/OrderModels.swift`
- Create: `Packages/EMCore/Sources/EMCore/TableRepository.swift`
- Create: `Packages/EMCore/Sources/EMCore/OrderRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift`

**Interfaces:**
- Consumes: `SupabaseConfig`, `emJSONDecoder`, `MenuItem` (Piano 1); il pattern `@Suite(.enabled(if: integrationEnabled))`.
- Produces: `Room`, `TableStatus`, `Order`, `OrderLine`, `OrderLineStatus`, `NewOrderLine`; `TableRepository.rooms()/tableStatus()`; `OrderRepository.openOrder(tableId:covers:waiterId:)/addLines(orderId:_:)/lines(orderId:)/closeOrder(_:)`.

- [ ] **Step 1: Scrivi il test di integrazione (fallisce)**

`Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled))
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

    @Test func openingTheSameTableTwiceReusesTheOrder() async throws {
        let client = try await loggedClient()
        let tables = try await TableRepository(client: client).tableStatus()
        let table = try #require(tables.first { $0.name == "2" })
        let orders = OrderRepository(client: client)

        let first = try await orders.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        let second = try await orders.openOrder(tableId: table.tableId, covers: 4, waiterId: nil)
        #expect(first == second, "due aperture dello stesso tavolo devono dare lo stesso conto")

        try await orders.closeOrder(first)
    }

    @Test func linesKeepThePriceTheyHadWhenSent() async throws {
        let client = try await loggedClient()
        let tables = try await TableRepository(client: client).tableStatus()
        let table = try #require(tables.first { $0.name == "3" })
        let menu = try await MenuRepository(client: client).items()
        let margherita = try #require(menu.first { $0.name == "Margherita" })
        let orders = OrderRepository(client: client)

        let orderId = try await orders.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        try await orders.addLines(orderId: orderId, [
            NewOrderLine(menuItemId: margherita.id, itemName: margherita.name,
                         unitPriceCents: margherita.priceCents, department: margherita.department,
                         quantity: 2, variants: ["senza basilico"], note: "ben cotta", course: 1)
        ])

        let lines = try await orders.lines(orderId: orderId)
        #expect(lines.count == 1)
        let line = try #require(lines.first)
        #expect(line.itemName == "Margherita")
        #expect(line.unitPriceCents == margherita.priceCents)
        #expect(line.quantity == 2)
        #expect(line.department == "pizzeria")
        #expect(line.note == "ben cotta")
        #expect(line.status == .inviata)

        try await orders.closeOrder(orderId)
    }

    @Test func closedOrderFreesTheTable() async throws {
        let client = try await loggedClient()
        let tableRepo = TableRepository(client: client)
        let table = try #require(try await tableRepo.tableStatus().first { $0.name == "4" })
        let orders = OrderRepository(client: client)

        let orderId = try await orders.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        #expect(try await tableRepo.tableStatus().first { $0.name == "4" }?.occupied == true)

        try await orders.closeOrder(orderId)
        #expect(try await tableRepo.tableStatus().first { $0.name == "4" }?.occupied == false)
    }
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter OrderRepositoryIntegrationTests`
Expected: FAIL a compilazione — `cannot find 'TableRepository' in scope`.

- [ ] **Step 3: Implementa i modelli**

`Packages/EMCore/Sources/EMCore/OrderModels.swift`:
```swift
import Foundation

public struct Room: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let sort: Int
}

/// Riga della vista `table_status`: tavolo piu' l'eventuale comanda aperta.
public struct TableStatus: Codable, Sendable, Identifiable, Equatable {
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

    enum CodingKeys: String, CodingKey {
        case tableId = "table_id"
        case roomId = "room_id"
        case name, seats, shape, covers, occupied
        case posX = "pos_x"
        case posY = "pos_y"
        case orderId = "order_id"
        case openedAt = "opened_at"
    }
}

public enum OrderLineStatus: String, Codable, Sendable, CaseIterable {
    case inviata, inPreparazione = "in_preparazione", pronta, servita
}

public struct OrderLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let menuItemId: UUID
    public let itemName: String
    public let unitPriceCents: Int
    public let department: String
    public let quantity: Int
    public let variants: [String]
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

/// Riga da inviare. Porta con se' nome, prezzo e reparto perche' vengono
/// congelati sul database al momento dell'invio.
public struct NewOrderLine: Codable, Sendable, Equatable {
    public let menuItemId: UUID
    public let itemName: String
    public let unitPriceCents: Int
    public let department: String
    public let quantity: Int
    public let variants: [String]
    public let note: String?
    public let course: Int

    public init(menuItemId: UUID, itemName: String, unitPriceCents: Int,
                department: String, quantity: Int, variants: [String] = [],
                note: String? = nil, course: Int = 1) {
        self.menuItemId = menuItemId
        self.itemName = itemName
        self.unitPriceCents = unitPriceCents
        self.department = department
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.course = course
    }

    enum CodingKeys: String, CodingKey {
        case quantity, variants, note, course, department
        case menuItemId = "menu_item_id"
        case itemName = "item_name"
        case unitPriceCents = "unit_price_cents"
    }
}
```

- [ ] **Step 4: Implementa i repository**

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
        try await client.from("table_status").select().order("name").execute().value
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

    /// Apre il conto del tavolo, o restituisce quello gia' aperto: la RPC
    /// garantisce che due camerieri sullo stesso tavolo non creino due conti.
    public func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws -> UUID {
        struct P: Encodable { let p_table_id: UUID; let p_covers: Int; let p_waiter_id: UUID? }
        return try await client.rpc("open_order",
            params: P(p_table_id: tableId, p_covers: covers, p_waiter_id: waiterId))
            .execute().value
    }

    public func addLines(orderId: UUID, _ lines: [NewOrderLine]) async throws {
        struct Row: Encodable {
            let order_id: UUID
            let menu_item_id: UUID
            let item_name: String
            let unit_price_cents: Int
            let department: String
            let quantity: Int
            let variants: [String]
            let note: String?
            let course: Int
        }
        let rows = lines.map {
            Row(order_id: orderId, menu_item_id: $0.menuItemId, item_name: $0.itemName,
                unit_price_cents: $0.unitPriceCents, department: $0.department,
                quantity: $0.quantity, variants: $0.variants, note: $0.note, course: $0.course)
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
        let now = ISO8601DateFormatter().string(from: Date())
        _ = try await client.from("orders")
            .update(Patch(status: "chiuso", closed_at: now))
            .eq("id", value: orderId).execute()
    }
}
```

- [ ] **Step 5: Verifica che passi**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter OrderRepositoryIntegrationTests`
Expected: PASS (4 test).

- [ ] **Step 6: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): modelli e repository di sala e comande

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
- Consumes: `TableRepository`, `Room`, `TableStatus` (Task 2); `EMTheme` (EMDesignSystem).
- Produces: `FloorPlanModel` (`@Observable`, `@MainActor`: `load()`, `rooms`, `tables(in:)`, `selectedRoom`, `lastError`); `FloorPlanView(model:onSelectTable:)`. **Non importa OrderTaking.**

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

- [ ] **Step 2: Scrivi i test (falliscono)**

`Packages/FloorPlanManager/Tests/FloorPlanManagerTests/FloorPlanModelTests.swift`:
```swift
import Foundation
import Testing
import EMCore
@testable import FloorPlanManager

func table(_ name: String, room: UUID, occupied: Bool) -> TableStatus {
    TableStatus(tableId: UUID(), roomId: room, name: name, seats: 4,
                posX: 0, posY: 0, shape: "square",
                orderId: occupied ? UUID() : nil,
                covers: occupied ? 2 : nil,
                openedAt: occupied ? Date() : nil,
                occupied: occupied)
}

@MainActor @Test func groupsTablesByRoom() {
    let sala = UUID(), dehors = UUID()
    let model = FloorPlanModel()
    model.apply(rooms: [Room(id: sala, name: "Sala", sort: 0),
                        Room(id: dehors, name: "Dehors", sort: 1)],
                tables: [table("1", room: sala, occupied: false),
                         table("2", room: sala, occupied: true),
                         table("D1", room: dehors, occupied: false)])

    #expect(model.tables(in: sala).map(\.name) == ["1", "2"])
    #expect(model.tables(in: dehors).map(\.name) == ["D1"])
}

@MainActor @Test func selectsTheFirstRoomByDefault() {
    let sala = UUID()
    let model = FloorPlanModel()
    model.apply(rooms: [Room(id: sala, name: "Sala", sort: 0)],
                tables: [table("1", room: sala, occupied: false)])
    #expect(model.selectedRoom?.name == "Sala")
}

@MainActor @Test func countsOccupiedTables() {
    let sala = UUID()
    let model = FloorPlanModel()
    model.apply(rooms: [Room(id: sala, name: "Sala", sort: 0)],
                tables: [table("1", room: sala, occupied: false),
                         table("2", room: sala, occupied: true),
                         table("3", room: sala, occupied: true)])
    #expect(model.occupiedCount(in: sala) == 2)
}

@MainActor @Test func emptyRoomsLeaveNoSelection() {
    let model = FloorPlanModel()
    model.apply(rooms: [], tables: [])
    #expect(model.selectedRoom == nil)
    #expect(model.tables(in: UUID()).isEmpty)
}
```

- [ ] **Step 3: Verifica che falliscano**

Run: `cd Packages/FloorPlanManager && swift test`
Expected: FAIL — `cannot find 'FloorPlanModel' in scope`.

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

    /// Separata da `load()` cosi' la logica di raggruppamento e' testabile
    /// senza database.
    public func apply(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        self.allTables = tables
        if selectedRoom == nil || !rooms.contains(where: { $0.id == selectedRoom?.id }) {
            selectedRoom = rooms.first
        }
    }

    public func load(using repository: TableRepository) async {
        do {
            async let rooms = repository.rooms()
            async let tables = repository.tableStatus()
            apply(rooms: try await rooms, tables: try await tables)
            lastError = nil
        } catch {
            // Non si azzera la mappa: una sala vuota per un errore di rete
            // toglierebbe al cameriere l'unico modo di aprire un tavolo.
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

/// La mappa e' la schermata di lavoro principale della sala: un tocco sul
/// tavolo apre la comanda.
public struct FloorPlanView: View {
    let model: FloorPlanModel
    let onSelectTable: (TableStatus) -> Void

    public init(model: FloorPlanModel, onSelectTable: @escaping (TableStatus) -> Void) {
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
                    ForEach(model.rooms) { room in Text(room.name).tag(Room.ID?.some(room.id)) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }

            if let room = model.selectedRoom {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)],
                              spacing: 12) {
                        ForEach(model.tables(in: room.id)) { table in
                            Button { onSelectTable(table) } label: { tile(table) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                Text("\(model.occupiedCount(in: room.id)) occupati su \(model.tables(in: room.id).count)")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ContentUnavailableView("Nessuna sala configurata", systemImage: "square.grid.2x2")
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
        .overlay(RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
            .stroke(table.occupied ? Color.orange : Color.green, lineWidth: 2))
    }
}
```

- [ ] **Step 6: Verifica che passino**

Run: `cd Packages/FloorPlanManager && swift test`
Expected: PASS (4 test).

- [ ] **Step 7: Commit**

```bash
git add Packages/FloorPlanManager
git commit -m "feat(sala): mappa sala con stato tavoli

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: OrderTaking — composizione della comanda

**Files:**
- Create: `Packages/OrderTaking/Package.swift`
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`
- Create: `Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`

**Interfaces:**
- Consumes: `MenuItem`, `NewOrderLine` (EMCore); `Money` (EMHardwareKit).
- Produces: `OrderDraft` (`@Observable`, `@MainActor`): `add(_:quantity:variants:note:course:)`, `remove(_:)`, `changeQuantity(_:to:)`, `items`, `total`, `isEmpty`, `newLines()`, `clear()`. **Non importa FloorPlanManager.**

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

- [ ] **Step 2: Scrivi i test (falliscono)**

`Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`:
```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking

func item(_ name: String, _ cents: Int, _ department: String) -> MenuItem {
    MenuItem(id: UUID(), categoryId: UUID(), name: name, priceCents: cents,
             vatRate: 10, department: department, variants: [], allergens: [],
             soldOut: false, sort: 0)
}

@MainActor @Test func sumsTheTotalInCents() {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2)
    draft.add(item("Caffe", 120, "bar"), quantity: 1)
    #expect(draft.total == Money(cents: 1720))
}

@MainActor @Test func sameDishWithDifferentVariantsStaysSeparate() {
    let draft = OrderDraft()
    let margherita = item("Margherita", 800, "pizzeria")
    draft.add(margherita, quantity: 1, variants: ["senza basilico"])
    draft.add(margherita, quantity: 1, variants: [])
    // Sono due piatti diversi per la cucina: non vanno sommati.
    #expect(draft.items.count == 2)
}

@MainActor @Test func sameDishSameVariantsMergesQuantity() {
    let draft = OrderDraft()
    let margherita = item("Margherita", 800, "pizzeria")
    draft.add(margherita, quantity: 1, variants: ["senza basilico"])
    draft.add(margherita, quantity: 2, variants: ["senza basilico"])
    #expect(draft.items.count == 1)
    #expect(draft.items.first?.quantity == 3)
}

@MainActor @Test func changingQuantityToZeroRemovesTheLine() {
    let draft = OrderDraft()
    draft.add(item("Caffe", 120, "bar"), quantity: 2)
    let line = try! #require(draft.items.first)
    draft.changeQuantity(line.id, to: 0)
    #expect(draft.isEmpty)
}

@MainActor @Test func producesLinesCarryingFrozenPriceAndDepartment() {
    let draft = OrderDraft()
    draft.add(item("Diavola", 1000, "pizzeria"), quantity: 2,
              variants: ["poco piccante"], note: "per bambino", course: 2)

    let lines = draft.newLines()
    #expect(lines.count == 1)
    let line = try! #require(lines.first)
    #expect(line.itemName == "Diavola")
    #expect(line.unitPriceCents == 1000)
    #expect(line.department == "pizzeria")
    #expect(line.quantity == 2)
    #expect(line.variants == ["poco piccante"])
    #expect(line.note == "per bambino")
    #expect(line.course == 2)
}

@MainActor @Test func clearEmptiesTheDraft() {
    let draft = OrderDraft()
    draft.add(item("Caffe", 120, "bar"), quantity: 1)
    draft.clear()
    #expect(draft.isEmpty)
    #expect(draft.total == .zero)
}
```

- [ ] **Step 3: Verifica che falliscano**

Run: `cd Packages/OrderTaking && swift test`
Expected: FAIL — `cannot find 'OrderDraft' in scope`.

- [ ] **Step 4: Implementa**

`Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`:
```swift
import Foundation
import Observation
import EMCore
import EMHardwareKit

/// Comanda in composizione, prima dell'invio. Vive solo sul device del
/// cameriere: diventa dati veri solo quando si preme "Invia".
@Observable
@MainActor
public final class OrderDraft {
    public private(set) var items: [DraftLine] = []

    public init() {}

    public struct DraftLine: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public let menuItemId: UUID
        public let name: String
        public let unitPriceCents: Int
        public let department: String
        public var quantity: Int
        public let variants: [String]
        public let note: String?
        public let course: Int

        public var total: Money { Money(cents: unitPriceCents * quantity) }

        /// Due righe si fondono solo se sono lo stesso piatto con le stesse
        /// varianti, la stessa nota e la stessa portata: per la cucina una
        /// "senza basilico" e una normale sono due preparazioni diverse.
        var mergeKey: String {
            "\(menuItemId)|\(variants.sorted().joined(separator: ","))|\(note ?? "")|\(course)"
        }
    }

    public var total: Money {
        items.reduce(Money.zero) { $0 + $1.total }
    }

    public var isEmpty: Bool { items.isEmpty }

    public func add(_ item: MenuItem, quantity: Int = 1,
                    variants: [String] = [], note: String? = nil, course: Int = 1) {
        guard quantity > 0 else { return }
        let line = DraftLine(menuItemId: item.id, name: item.name,
                             unitPriceCents: item.priceCents, department: item.department,
                             quantity: quantity, variants: variants, note: note, course: course)
        if let index = items.firstIndex(where: { $0.mergeKey == line.mergeKey }) {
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

    /// Righe pronte per il database: portano con se' nome, prezzo e reparto,
    /// che verranno congelati sulla comanda.
    public func newLines() -> [NewOrderLine] {
        items.map {
            NewOrderLine(menuItemId: $0.menuItemId, itemName: $0.name,
                         unitPriceCents: $0.unitPriceCents, department: $0.department,
                         quantity: $0.quantity, variants: $0.variants,
                         note: $0.note, course: $0.course)
        }
    }
}
```

- [ ] **Step 5: Verifica che passino**

Run: `cd Packages/OrderTaking && swift test`
Expected: PASS (6 test).

- [ ] **Step 6: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): bozza comanda con fusione righe e prezzo congelato

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: OrderTaking — comande su carta, una per reparto

**Files:**
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderPrintBuilder.swift`
- Create: `Packages/OrderTaking/Tests/OrderTakingTests/OrderPrintBuilderTests.swift`

**Interfaces:**
- Consumes: `OrderDraft.DraftLine` (Task 4), `PrintJob` (EMHardwareKit).
- Produces: `OrderPrintBuilder.jobs(tableName:waiter:time:lines:) -> [String: PrintJob]` — una comanda per reparto. L'app la manda alla stampante giusta via `HardwareRegistry`.

- [ ] **Step 1: Scrivi i test (falliscono)**

`Packages/OrderTaking/Tests/OrderTakingTests/OrderPrintBuilderTests.swift`:
```swift
import Foundation
import Testing
import EMHardwareKit
@testable import OrderTaking

@MainActor
func draftWithMixedDepartments() -> [OrderDraft.DraftLine] {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), quantity: 2, variants: ["senza basilico"])
    draft.add(item("Diavola", 1000, "pizzeria"), quantity: 1)
    draft.add(item("Caffe", 120, "bar"), quantity: 3, note: "decaffeinato")
    return draft.items
}

@MainActor @Test func buildsOneJobPerDepartment() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: draftWithMixedDepartments())
    #expect(Set(jobs.keys) == ["pizzeria", "bar"])
}

@MainActor @Test func eachJobCarriesOnlyItsOwnDepartmentLines() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: draftWithMixedDepartments())
    let pizzeria = try! #require(jobs["pizzeria"])
    let texts = pizzeria.lines.map(\.text)
    #expect(texts.contains { $0.contains("Margherita") })
    #expect(texts.contains { $0.contains("Diavola") })
    #expect(!texts.contains { $0.contains("Caffe") })
}

@MainActor @Test func headerCarriesTableWaiterAndTime() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: draftWithMixedDepartments())
    let bar = try! #require(jobs["bar"])
    #expect(bar.title == "TAVOLO 12")
    #expect(bar.subtitle?.contains("Mario") == true)
    #expect(bar.subtitle?.contains("20:14") == true)
}

@MainActor @Test func variantsAndNotesArePrintedIndented() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: draftWithMixedDepartments())
    let pizzeria = try! #require(jobs["pizzeria"])
    let variant = try! #require(pizzeria.lines.first { $0.text.contains("senza basilico") })
    #expect(variant.indented, "le varianti vanno rientrate sotto il piatto")

    let bar = try! #require(jobs["bar"])
    let note = try! #require(bar.lines.first { $0.text.contains("decaffeinato") })
    #expect(note.indented)
}

@MainActor @Test func quantityTravelsWithTheLine() {
    let jobs = OrderPrintBuilder.jobs(tableName: "12", waiter: "Mario",
                                      time: "20:14", lines: draftWithMixedDepartments())
    let bar = try! #require(jobs["bar"])
    let caffe = try! #require(bar.lines.first { $0.text.contains("Caffe") })
    #expect(caffe.quantity == 3)
}

@MainActor @Test func noLinesMeansNoJobs() {
    #expect(OrderPrintBuilder.jobs(tableName: "1", waiter: "X", time: "10:00", lines: []).isEmpty)
}
```

- [ ] **Step 2: Verifica che falliscano**

Run: `cd Packages/OrderTaking && swift test --filter OrderPrintBuilderTests`
Expected: FAIL — `cannot find 'OrderPrintBuilder' in scope`.

- [ ] **Step 3: Implementa**

`Packages/OrderTaking/Sources/OrderTaking/OrderPrintBuilder.swift`:
```swift
import Foundation
import EMHardwareKit

/// Trasforma le righe di una comanda nelle stampe di reparto: la pizzeria non
/// deve vedere i caffe' e il bar non deve vedere le pizze.
public enum OrderPrintBuilder {
    public static func jobs(tableName: String, waiter: String, time: String,
                            lines: [OrderDraft.DraftLine]) -> [String: PrintJob] {
        let byDepartment = Dictionary(grouping: lines, by: \.department)
        return byDepartment.mapValues { departmentLines in
            var printed: [PrintJob.Line] = []
            for line in departmentLines.sorted(by: { $0.course < $1.course }) {
                printed.append(.init(text: line.name, quantity: line.quantity))
                for variant in line.variants {
                    printed.append(.init(text: variant, indented: true))
                }
                if let note = line.note, !note.isEmpty {
                    printed.append(.init(text: note, indented: true))
                }
            }
            return PrintJob(title: "TAVOLO \(tableName)",
                            subtitle: "\(waiter) · \(time)",
                            lines: printed)
        }
    }
}
```

- [ ] **Step 4: Verifica che passino**

Run: `cd Packages/OrderTaking && swift test`
Expected: PASS (13 test: 6 del Task 4 + 7 di questo).

- [ ] **Step 5: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): comande su carta separate per reparto

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: OrderTaking — la schermata di presa comanda

**Files:**
- Create: `Packages/OrderTaking/Sources/OrderTaking/OrderTakingView.swift`

**Interfaces:**
- Consumes: `OrderDraft` (Task 4), `MenuCategory`/`MenuItem` (EMCore), `EMButton` (EMDesignSystem).
- Produces: `OrderTakingView(tableName:categories:items:draft:onSend:)` — griglia categorie/piatti, riepilogo, bottone invia. Nessuna chiamata di rete al suo interno: riceve i dati e restituisce l'intenzione di inviare.

- [ ] **Step 1: Implementa la vista (niente TDD: e' composizione, la logica sta in OrderDraft)**

`Packages/OrderTaking/Sources/OrderTaking/OrderTakingView.swift`:
```swift
import SwiftUI
import EMCore
import EMDesignSystem

public struct OrderTakingView: View {
    let tableName: String
    let categories: [MenuCategory]
    let items: [MenuItem]
    let draft: OrderDraft
    let onSend: () -> Void

    @State private var selectedCategory: MenuCategory?
    @State private var course = 1

    public init(tableName: String, categories: [MenuCategory], items: [MenuItem],
                draft: OrderDraft, onSend: @escaping () -> Void) {
        self.tableName = tableName
        self.categories = categories
        self.items = items
        self.draft = draft
        self.onSend = onSend
    }

    public var body: some View {
        HStack(spacing: 0) {
            categoryColumn
            Divider()
            dishGrid
            Divider()
            summaryColumn.frame(width: 300)
        }
        .navigationTitle("Tavolo \(tableName)")
        .onAppear { if selectedCategory == nil { selectedCategory = categories.first } }
    }

    private var categoryColumn: some View {
        List(categories, selection: Binding(
            get: { selectedCategory?.id },
            set: { id in selectedCategory = categories.first { $0.id == id } }
        )) { category in
            Text(category.name).font(.title3).tag(category.id)
        }
        .frame(width: 200)
    }

    private var dishGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(items.filter { $0.categoryId == selectedCategory?.id }) { item in
                    Button {
                        draft.add(item, quantity: 1, course: course)
                    } label: {
                        VStack(spacing: 4) {
                            Text(item.name).font(.headline).multilineTextAlignment(.center)
                            Text(Money(cents: item.priceCents).formatted()).font(.caption)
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
                    // Un piatto esaurito non si puo' ordinare: lo si vede subito.
                    .disabled(item.soldOut)
                    .opacity(item.soldOut ? 0.4 : 1)
                }
            }
            .padding()
        }
    }

    private var summaryColumn: some View {
        VStack(spacing: 0) {
            Picker("Portata", selection: $course) {
                Text("1ª").tag(1); Text("2ª").tag(2); Text("Dessert").tag(3)
            }
            .pickerStyle(.segmented)
            .padding()

            List {
                ForEach(draft.items) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(line.quantity) × \(line.name)")
                            Spacer()
                            Text(line.total.formatted())
                        }
                        ForEach(line.variants, id: \.self) { variant in
                            Text("  \(variant)").font(.caption).foregroundStyle(.secondary)
                        }
                        if let note = line.note {
                            Text("  \(note)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("portata \(line.course)").font(.caption2).foregroundStyle(.tertiary)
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

            EMButton("Invia comanda", action: onSend)
                .disabled(draft.isEmpty)
                .padding()
        }
    }
}
```

- [ ] **Step 2: Verifica che compili e che i test restino verdi**

Run: `cd Packages/OrderTaking && swift build && swift test`
Expected: build senza warning, 13 test PASS.

- [ ] **Step 3: Commit**

```bash
git add Packages/OrderTaking
git commit -m "feat(comande): schermata di presa comanda

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: L'app mette insieme sala, comanda e stampa

**Files:**
- Create: `App/SalaFlowModel.swift`
- Create: `App/SalaHomeView.swift`
- Modify: `App/RootView.swift` (la home `sala` apre la mappa)
- Modify: `project.yml` (aggiungi FloorPlanManager e OrderTaking)
- Modify: `scripts/verify.sh` solo se il ciclo su `Packages/*/` non prende i nuovi package

**Interfaces:**
- Consumes: tutto quanto sopra + `HardwareComposer`/`HardwareRegistry` (Piano 2).
- Produces: `SalaFlowModel` (apre il tavolo, invia le righe, stampa per reparto, riporta gli errori) e `SalaHomeView` (mappa → comanda → invio).

- [ ] **Step 1: Collega i package**

In `project.yml`, sotto `packages:`:
```yaml
  FloorPlanManager:
    path: Packages/FloorPlanManager
  OrderTaking:
    path: Packages/OrderTaking
```
e fra le `dependencies:` del target `EasyManager`:
```yaml
      - package: FloorPlanManager
      - package: OrderTaking
```

- [ ] **Step 2: Scrivi il modello di flusso**

`App/SalaFlowModel.swift`:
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
    var lastError: String?
    var lastMessage: String?
    var sending = false

    let client: SupabaseClient
    let staff: Staff

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
    }

    func loadMenu() async {
        do {
            let repo = MenuRepository(client: client)
            async let categories = repo.categories()
            async let items = repo.items()
            self.categories = try await categories
            self.items = try await items
        } catch {
            lastError = "Menu non caricato: \(error.localizedDescription)"
        }
    }

    /// Invia la comanda: prima i dati (che sono la verita'), poi la carta.
    /// Se la stampa fallisce la comanda resta valida e in cucina si vede lo
    /// stesso sul monitor: si segnala l'errore senza perdere l'ordine.
    func send(draft: OrderDraft, table: TableStatus, devices: [DeviceRow]) async {
        guard !draft.isEmpty else { return }
        sending = true
        defer { sending = false }

        let orders = OrderRepository(client: client)
        let orderId: UUID
        do {
            orderId = try await orders.openOrder(tableId: table.tableId,
                                                 covers: table.covers ?? table.seats,
                                                 waiterId: staff.id)
            try await orders.addLines(orderId: orderId, draft.newLines())
        } catch {
            lastError = "Comanda NON inviata: \(error.localizedDescription)"
            return
        }

        let jobs = OrderPrintBuilder.jobs(tableName: table.name, waiter: staff.name,
                                          time: Self.hhmm(Date()), lines: draft.items)
        draft.clear()
        lastMessage = "Comanda inviata."

        let registry = await HardwareComposer.buildRegistry(from: devices)
        var printFailures: [String] = []
        for (department, job) in jobs {
            do {
                try await registry.receiptPrinter(department: department).print(job)
            } catch let error as HardwareError {
                printFailures.append("\(department): \(error.displayMessage)")
            } catch {
                printFailures.append("\(department): \(error.localizedDescription)")
            }
        }
        if !printFailures.isEmpty {
            lastError = "Comanda salvata, ma la stampa e' fallita — "
                + printFailures.joined(separator: "; ")
        }
    }

    static func hhmm(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}
```

- [ ] **Step 3: Scrivi la schermata di sala**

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
    @State private var devices: [DeviceRow] = []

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
            OrderTakingView(tableName: table.name,
                            categories: flow.categories,
                            items: flow.items,
                            draft: draft) {
                Task {
                    await flow.send(draft: draft, table: table, devices: devices)
                    await floor.load(using: TableRepository(client: client))
                    if flow.lastError == nil { selected = nil }
                }
            }
            .overlay(alignment: .bottom) { banner }
        }
        .overlay(alignment: .bottom) { banner }
        .task {
            await floor.load(using: TableRepository(client: client))
            await flow.loadMenu()
            devices = (try? await DeviceRepository(client: client).devices()) ?? []
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let error = flow.lastError {
            Text(error).padding().background(.red.opacity(0.85))
                .foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 10))
                .padding()
        } else if let message = flow.lastMessage {
            Text(message).padding().background(.green.opacity(0.85))
                .foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius: 10))
                .padding()
        }
    }
}
```

- [ ] **Step 4: Collega la home di sala**

In `App/RootView.swift`, dentro `roleHome(station:staff:)`, sostituisci il contenuto del `VStack` per il ruolo `sala` aggiungendo prima del blocco admin:
```swift
                if station.role == .sala {
                    NavigationLink("Apri sala") {
                        SalaHomeView(client: model.client, staff: staff)
                    }
                }
```

- [ ] **Step 5: Verifica**

Run:
```bash
cd /Users/zens/easymanager
xcodegen generate
EM_IT=1 ./scripts/verify.sh
```
Expected: `VERIFY OK`, con i test di tutti e sei i package e `BUILD SUCCEEDED`.

Poi la prova sul simulatore (`iPad Pro 11-inch (M4)`): entra come `sala1@dev.local` / `dev-password`, PIN `1111` (Mario) → "Apri sala" → devono comparire i 6 tavoli con i due segmenti Sala/Dehors, tutti verdi (liberi). Tocca il tavolo 1, aggiungi una Margherita, invia: il banner deve dire che la comanda è stata inviata **ma la stampa è fallita** (gli IP del seed non esistono) — è il risultato atteso e dimostra che l'ordine sopravvive alla stampante rotta. Tornando alla mappa il tavolo 1 deve essere arancione (occupato).

Verifica infine sul database che la riga sia arrivata col prezzo congelato:
```bash
DB=$(docker ps --filter name=supabase_db --format '{{.Names}}' | head -1)
docker exec -i "$DB" psql -U postgres -d postgres -c \
  "select item_name, quantity, unit_price_cents, department, status from order_lines"
```

- [ ] **Step 6: Commit**

```bash
git add App project.yml scripts/verify.sh
git commit -m "feat(app): flusso di sala — mappa, comanda, invio e stampa per reparto

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

## Note per chi esegue

- **Il prezzo congelato non è un dettaglio.** `order_lines` copia nome, prezzo e reparto dal menù al momento dell'invio. Se il titolare ritocca il listino a metà servizio, i conti già aperti non devono cambiare importo: sarebbe un modo eccellente di litigare col cliente al momento di pagare.
- **Un solo conto aperto per tavolo**, garantito da un indice unico e dalla RPC `open_order`. Due camerieri che aprono lo stesso tavolo nello stesso momento ottengono lo stesso conto, non due.
- **La stampa non è la verità.** L'ordine è salvato prima di stampare; se la stampante è rotta la comanda esiste comunque e si vedrà sul monitor di cucina (Piano 4). L'errore va mostrato, non ingoiato — ma non deve annullare l'ordine.
- Lo stato dei tavoli è una **vista**, non una colonna: un tavolo è occupato se ha una comanda aperta. Niente da tenere sincronizzato a mano.
- `FloorPlanManager` e `OrderTaking` non si conoscono: se ti ritrovi a volerli far parlare, il posto giusto è `EMCore` (dati) o l'app (composizione).
