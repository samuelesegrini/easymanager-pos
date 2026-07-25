# Kitchen Display (Piano 4) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `KitchenDisplay` package — a live, per-department kitchen board on the existing `order_lines` data, with ticket + aggregate views, wait-time colour escalation, an always-visible overview bar, and single-tap status advance.

**Architecture:** The Piano 3 schema already carries everything the kitchen needs (`order_lines.department`/`status`/`course`, both `orders` and `order_lines` in the realtime publication, RLS letting `cucina` update `status`). Piano 4 adds only (1) a read-model view `kitchen_lines` joining live lines to their order/table context, (2) two `OrderRepository` methods in EMCore, and (3) the `KitchenDisplay` package: pure grouping/escalation logic (unit-tested), an `@Observable` `KitchenBoard` that loads + subscribes + advances (integration-tested), and SwiftUI views (preview-covered). The app renders `KitchenBoardView` for the `cucina` role.

**Tech Stack:** Swift 6 / SwiftUI (iOS 17+), Swift Testing, supabase-swift (Realtime + PostgREST), local Supabase (Postgres) for integration checks via `docker exec`.

## Global Constraints

- **Platforms `[.iOS("27.0"), .macOS("27.0")]`** — match the monorepo packages (e.g. `Packages/OrderTaking/Package.swift`); the code raised the floor past the spec's iOS 17, and `.macOS` lets `swift test` run on the host. Swift 6 strict concurrency.
- **Only external dependency is `supabase-swift`.** `KitchenDisplay` depends solely on `EMCore` + `EMDesignSystem`; feature packages never import each other, they share data through `EMCore`. (spec §4)
- **Domain language is Italian** — types, copy, commit messages match the existing codebase (`inviata`, `pronta`, `reparto`, `passe`).
- **Tests are Swift Testing** (`import Testing`, `@Test`, `#expect`, `#require`). Integration suites gate on `EM_IT` and serialize: `@Suite(.enabled(if: integrationEnabled), .serialized)` where `integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"`.
- **Integration login** is `sala1@dev.local` / `dev-password` via `SupabaseConfig.makeClient()`; seed has rooms `Sala`/`Dehors`, tables `1`–`5`,`D1`,`D2`, menu item `Margherita` (department `pizzeria`), staff `Mario`.
- **DB checks are bash harnesses** in `scripts/`, run through `docker exec -i "$CONTAINER" psql`, wrapped in `begin; … rollback;`, asserting under `set_config('request.jwt.claims', …)` + `set local role authenticated`. `psql` is not installed on the host — always go through the container.
- **`supabase db reset`** reapplies all migrations + seed; run it after adding a migration before the DB harness.
- Realtime target for comanda→KDS is **< 1 s** (spec §3).

---

### Task 1: DB read-model `kitchen_lines` + harness

**Files:**
- Create: `supabase/migrations/00006_kitchen.sql`
- Create: `scripts/check_kitchen_db.sh`
- Modify: `scripts/verify.sh` (add the new harness to the `EM_IT` block)

**Interfaces:**
- Consumes: existing tables `order_lines`, `orders`, `tables`; existing RPC `submit_order`; existing `station_role()`.
- Produces: view `public.kitchen_lines(id, order_id, item_name, quantity, variants, note, department, course, status, created_at, channel, order_opened_at, table_name)` — `security_invoker`, `select` granted to `authenticated`. Rows only for open orders whose line is not yet `servita`.

- [ ] **Step 1: Write the failing harness**

Create `scripts/check_kitchen_db.sh`:

```bash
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
```

Then make it executable:

```bash
chmod +x scripts/check_kitchen_db.sh
```

- [ ] **Step 2: Run it to verify it fails**

Run: `./scripts/check_kitchen_db.sh`
Expected: FAIL — `kitchen_lines` does not exist yet (the `security_invoker` assert prints `FAIL: kitchen_lines e security_invoker -- atteso 't', ottenuto 'f'`).

- [ ] **Step 3: Write the migration**

Create `supabase/migrations/00006_kitchen.sql`:

```sql
-- Read model per il Kitchen Display: le righe ancora "vive" (ordine aperto, riga
-- non ancora servita) con il contesto d'ordine che serve al passe (tavolo, canale,
-- istante d'apertura). Una sola vista per tutti i reparti: il filtro per reparto lo
-- mette il chiamante con WHERE department = ..., sfruttando l'indice
-- order_lines_by_department (department, status) creato nel Piano 3.
-- security_invoker: valgono le RLS delle tabelle sotto (read_order_lines, read_orders,
-- read_tables concedono già il select ad authenticated), niente permessi nuovi.
create view kitchen_lines with (security_invoker = true) as
select l.id,
       l.order_id,
       l.item_name,
       l.quantity,
       l.variants,
       l.note,
       l.department,
       l.course,
       l.status,
       l.created_at,
       o.channel,
       o.opened_at as order_opened_at,
       t.name      as table_name
from order_lines l
join orders o on o.id = l.order_id
left join tables t on t.id = o.table_id
where o.status = 'aperto'
  and l.status <> 'servita';

grant select on kitchen_lines to authenticated;
```

- [ ] **Step 4: Reset the DB and run the harness**

Run:
```bash
supabase db reset && ./scripts/check_kitchen_db.sh
```
Expected: `KITCHEN DB OK`.

- [ ] **Step 5: Wire the harness into verify.sh**

In `scripts/verify.sh`, inside the `if [ "${EM_IT:-0}" = "1" ]; then` block, add the kitchen harness right after the order harnesses:

```bash
  echo "== Order DB harnesses =="
  ./scripts/check_orders_db.sh
  ./scripts/check_open_order_concurrency.sh
  ./scripts/check_order_line_lock.sh
  ./scripts/check_order_harness_cleanup.sh
  echo "== Kitchen DB harness =="
  ./scripts/check_kitchen_db.sh
```

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00006_kitchen.sql scripts/check_kitchen_db.sh scripts/verify.sh
git commit -m "feat(db): vista read-model kitchen_lines per il Kitchen Display"
```

---

### Task 2: EMCore — `KitchenLine` model + repository methods

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (add `KitchenLine` + its `#if DEBUG` previews)
- Modify: `Packages/EMCore/Sources/EMCore/OrderRepository.swift` (add `activeKitchenLines` + `advanceLine`)
- Modify: `Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift` (add one integration test)

**Interfaces:**
- Consumes: `kitchen_lines` view (Task 1); existing `OrderVariant`, `OrderChannel`, `OrderLineStatus`; existing `OrderRepository` (`submitOrder`, `closeOrder`).
- Produces:
  - `public struct KitchenLine: Codable, Sendable, Identifiable, Equatable` with `id, orderId, itemName, quantity, variants: [OrderVariant], note: String?, department, course, status: OrderLineStatus, createdAt, channel: OrderChannel, orderOpenedAt, tableName: String?`.
  - `func activeKitchenLines(department: String) async throws -> [KitchenLine]`
  - `func advanceLine(_ id: UUID, to status: OrderLineStatus) async throws`
  - `KitchenLine.previewList` (DEBUG) for package previews.

- [ ] **Step 1: Write the failing integration test**

In `Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift`, add inside the suite:

```swift
    @Test func kitchenLinesShowDepartmentWorkAndClearWhenServed() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "4" })
        let margherita = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = OrderRepository(client: client)

        let submitted = try await repo.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: margherita.id, quantity: 1)])
        let line = try #require(submitted.first)

        let active = try await repo.activeKitchenLines(department: line.department)
        let mine = try #require(active.first { $0.id == line.id })
        #expect(mine.itemName == "Margherita")
        #expect(mine.tableName == "4")
        #expect(mine.channel == .sala)
        #expect(mine.status == .inviata)

        try await repo.advanceLine(line.id, to: .inPreparazione)
        let cooking = try await repo.activeKitchenLines(department: line.department)
        #expect(cooking.first { $0.id == line.id }?.status == .inPreparazione)

        try await repo.advanceLine(line.id, to: .servita)
        let served = try await repo.activeKitchenLines(department: line.department)
        #expect(served.first { $0.id == line.id } == nil)

        try await repo.closeOrder(line.orderId)
    }
```

- [ ] **Step 2: Run it to verify it fails**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter kitchenLinesShowDepartmentWorkAndClearWhenServed`
Expected: FAIL to **compile** — `activeKitchenLines`/`advanceLine`/`KitchenLine` don't exist yet.

- [ ] **Step 3: Add the `KitchenLine` model**

In `Packages/EMCore/Sources/EMCore/OrderModels.swift`, after the `OrderLine` struct (before `NewOrderLine`), add:

```swift
/// Una riga viva vista dal Kitchen Display: la riga d'ordine più il contesto che
/// serve al passe (tavolo, canale, apertura). Sola lettura dalla vista
/// `kitchen_lines`, che esclude già le righe servite e gli ordini chiusi.
public struct KitchenLine: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// L'``Order`` a cui la riga appartiene: è anche la chiave del "ticket".
    public let orderId: UUID
    /// Il nome del piatto, congelato al momento dell'ordine.
    public let itemName: String
    /// Il numero di unità.
    public let quantity: Int
    /// Le varianti scelte per la riga.
    public let variants: [OrderVariant]
    /// La nota libera per la cucina, se presente.
    public let note: String?
    /// Il reparto di produzione: è il filtro della board.
    public let department: String
    /// La portata (1ª, 2ª, dessert…).
    public let course: Int
    /// Lo stato di avanzamento.
    public let status: OrderLineStatus
    /// L'istante in cui la riga è stata inviata: la base dell'età/escalation.
    public let createdAt: Date
    /// Il canale dell'ordine (sala/asporto/delivery).
    public let channel: OrderChannel
    /// L'apertura dell'ordine, per l'età del ticket.
    public let orderOpenedAt: Date
    /// Il nome del tavolo, se l'ordine è al tavolo; `nil` per asporto/delivery.
    public let tableName: String?

    public init(id: UUID, orderId: UUID, itemName: String, quantity: Int,
                variants: [OrderVariant], note: String?, department: String,
                course: Int, status: OrderLineStatus, createdAt: Date,
                channel: OrderChannel, orderOpenedAt: Date, tableName: String?) {
        self.id = id
        self.orderId = orderId
        self.itemName = itemName
        self.quantity = quantity
        self.variants = variants
        self.note = note
        self.department = department
        self.course = course
        self.status = status
        self.createdAt = createdAt
        self.channel = channel
        self.orderOpenedAt = orderOpenedAt
        self.tableName = tableName
    }

    enum CodingKeys: String, CodingKey {
        case id, quantity, variants, note, department, course, status, channel
        case orderId = "order_id"
        case itemName = "item_name"
        case createdAt = "created_at"
        case orderOpenedAt = "order_opened_at"
        case tableName = "table_name"
    }
}
```

- [ ] **Step 4: Add the repository methods**

In `Packages/EMCore/Sources/EMCore/OrderRepository.swift`, add inside `OrderRepository` (after `lines(orderId:)`):

```swift
    /// Le righe vive di un reparto, per il Kitchen Display: ordini aperti, righe
    /// non ancora servite, dalla più vecchia (la prima da evadere) in giù.
    /// - Parameter department: Il reparto della postazione (es. `"cucina"`, `"pizzeria"`).
    /// - Returns: Le ``KitchenLine`` del reparto, ordinate per creazione.
    /// - Throws: Un errore di rete o di decodifica se la query fallisce.
    public func activeKitchenLines(department: String) async throws -> [KitchenLine] {
        try await client.from("kitchen_lines").select()
            .eq("department", value: department)
            .order("created_at")
            .execute().value
    }

    /// Avanza lo stato di una riga con un tap al passe. Aggiorna solo `status`,
    /// l'unico campo che la cucina può toccare (RLS `staff_update_line_status`).
    /// - Parameters:
    ///   - id: La riga da avanzare.
    ///   - status: Il nuovo stato.
    /// - Throws: Un errore di rete se l'aggiornamento fallisce.
    public func advanceLine(_ id: UUID, to status: OrderLineStatus) async throws {
        struct Patch: Encodable { let status: String }
        _ = try await client.from("order_lines")
            .update(Patch(status: status.rawValue))
            .eq("id", value: id).execute()
    }
```

- [ ] **Step 5: Run the integration test to verify it passes**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter kitchenLinesShowDepartmentWorkAndClearWhenServed`
Expected: PASS. (Requires local Supabase up; if `Could not connect to … 54321`, `supabase start && supabase db reset` first — see the environment notes.)

- [ ] **Step 6: Add DEBUG preview data**

In `Packages/EMCore/Sources/EMCore/OrderModels.swift`, inside the existing `#if DEBUG … #endif` block at the end, add:

```swift
public extension KitchenLine {
    /// Una riga finta per le preview della board. `ageSeconds` sposta la creazione
    /// indietro nel tempo così l'escalation cromatica si vede senza aspettare.
    static func preview(_ item: String, qty: Int = 1,
                        status: OrderLineStatus = .inviata, course: Int = 1,
                        ageSeconds: TimeInterval = 0, table: String? = "12",
                        note: String? = nil, department: String = "cucina",
                        order: UUID = UUID()) -> KitchenLine {
        KitchenLine(id: UUID(), orderId: order, itemName: item, quantity: qty,
                    variants: [], note: note, department: department, course: course,
                    status: status, createdAt: Date(timeIntervalSinceNow: -ageSeconds),
                    channel: .sala, orderOpenedAt: Date(timeIntervalSinceNow: -ageSeconds),
                    tableName: table)
    }

    /// Un mix pensato per le preview: due tavoli, stati e attese diverse.
    static let previewList: [KitchenLine] = {
        let t12 = UUID(), t7 = UUID()
        return [
            .preview("Margherita", qty: 2, status: .inviata, ageSeconds: 30, table: "12", order: t12),
            .preview("Diavola", status: .inPreparazione, ageSeconds: 520, table: "12",
                     note: "poco piccante", order: t12),
            .preview("Frittura", qty: 3, status: .inviata, course: 1, ageSeconds: 950, table: "7", order: t7),
            .preview("Tiramisù", status: .pronta, course: 2, ageSeconds: 60, table: "7", order: t7),
        ]
    }()
}
```

- [ ] **Step 7: Run the whole EMCore unit suite (no regressions)**

Run: `cd Packages/EMCore && swift test`
Expected: PASS (non-integration tests all green; the new integration test is skipped without `EM_IT`).

- [ ] **Step 8: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/OrderModels.swift \
        Packages/EMCore/Sources/EMCore/OrderRepository.swift \
        Packages/EMCore/Tests/EMCoreTests/OrderRepositoryIntegrationTests.swift
git commit -m "feat(core): KitchenLine + activeKitchenLines/advanceLine per il KDS"
```

---

### Task 3: KitchenDisplay package skeleton + pure logic

**Files:**
- Create: `Packages/KitchenDisplay/Package.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/WaitLevel.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/LineStatus+Next.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenTicket.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenAggregate.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenOverview.swift`
- Create: `Packages/KitchenDisplay/Tests/KitchenDisplayTests/PureLogicTests.swift`

**Interfaces:**
- Consumes: `EMCore.KitchenLine`, `EMCore.OrderLineStatus`, `EMCore.OrderChannel`, `EMCore.OrderVariant`.
- Produces:
  - `enum WaitLevel { case calmo, attesa, ritardo }`, `struct WaitThresholds(warning:late:)` (defaults 480 s / 900 s, `.standard`), `WaitLevel.of(ageSeconds:thresholds:) -> WaitLevel`.
  - `OrderLineStatus.next -> OrderLineStatus?` (`inviata→inPreparazione→pronta→servita→nil`).
  - `struct KitchenTicket(id:tableName:channel:openedAt:lines:)` + `kitchenTickets(from:) -> [KitchenTicket]`.
  - `struct KitchenAggregate(id:itemName:variants:totalQuantity:oldestCreatedAt:)` + `kitchenAggregates(from:) -> [KitchenAggregate]`.
  - `struct KitchenOverview(ticketCount:oldestWaitSeconds:inviate:inPreparazione:pronte:)` + `kitchenOverview(from:now:) -> KitchenOverview`.

- [ ] **Step 1: Create the package manifest**

Create `Packages/KitchenDisplay/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KitchenDisplay",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "KitchenDisplay", targets: ["KitchenDisplay"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "KitchenDisplay",
                dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "KitchenDisplayTests", dependencies: ["KitchenDisplay"]),
    ]
)
```

> Same shape as `Packages/OrderTaking/Package.swift` (clean manifest, no extra `swiftSettings`). `.macOS("27.0")` is required so `swift test` builds on the host Mac.

- [ ] **Step 2: Write the failing pure-logic tests**

Create `Packages/KitchenDisplay/Tests/KitchenDisplayTests/PureLogicTests.swift`:

```swift
import Foundation
import Testing
import EMCore
@testable import KitchenDisplay

struct WaitLevelTests {
    @Test func escalatesAtThresholds() {
        let t = WaitThresholds(warning: 480, late: 900)
        #expect(WaitLevel.of(ageSeconds: 0, thresholds: t) == .calmo)
        #expect(WaitLevel.of(ageSeconds: 479, thresholds: t) == .calmo)
        #expect(WaitLevel.of(ageSeconds: 480, thresholds: t) == .attesa)
        #expect(WaitLevel.of(ageSeconds: 899, thresholds: t) == .attesa)
        #expect(WaitLevel.of(ageSeconds: 900, thresholds: t) == .ritardo)
    }
}

struct LineStatusNextTests {
    @Test func advancesThroughToServed() {
        #expect(OrderLineStatus.inviata.next == .inPreparazione)
        #expect(OrderLineStatus.inPreparazione.next == .pronta)
        #expect(OrderLineStatus.pronta.next == .servita)
        #expect(OrderLineStatus.servita.next == nil)
    }
}

struct KitchenTicketTests {
    @Test func groupsByOrderOldestFirstLinesByCourse() {
        let a = UUID(), b = UUID()
        let lines = [
            KitchenLine.preview("Dolce", course: 2, ageSeconds: 100, table: "1", order: a),
            KitchenLine.preview("Primo", course: 1, ageSeconds: 100, table: "1", order: a),
            KitchenLine.preview("Antipasto", ageSeconds: 500, table: "2", order: b),
        ]
        let tickets = kitchenTickets(from: lines)
        #expect(tickets.map(\.tableName) == ["2", "1"])          // b più vecchio -> primo
        #expect(tickets[1].lines.map(\.itemName) == ["Primo", "Dolce"]) // portata 1 poi 2
    }
}

struct KitchenAggregateTests {
    @Test func sumsTodoByDishAndIgnoresReady() throws {
        let lines = [
            KitchenLine.preview("Frittura", qty: 3, status: .inviata),
            KitchenLine.preview("Frittura", qty: 2, status: .inPreparazione),
            KitchenLine.preview("Frittura", qty: 9, status: .pronta),   // pronta: esclusa
            KitchenLine.preview("Insalata", qty: 1, status: .inviata),
        ]
        let aggs = kitchenAggregates(from: lines)
        let frittura = try #require(aggs.first { $0.itemName == "Frittura" })
        #expect(frittura.totalQuantity == 5)
        #expect(aggs.contains { $0.itemName == "Insalata" && $0.totalQuantity == 1 })
    }
}

struct KitchenOverviewTests {
    @Test func countsTicketsStatusesAndOldestWait() {
        let now = Date(timeIntervalSince1970: 10_000)
        let a = UUID(), b = UUID()
        let lines = [
            KitchenLine(id: UUID(), orderId: a, itemName: "X", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .inviata,
                        createdAt: now.addingTimeInterval(-120), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-120), tableName: "1"),
            KitchenLine(id: UUID(), orderId: a, itemName: "Y", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .pronta,
                        createdAt: now.addingTimeInterval(-30), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-120), tableName: "1"),
            KitchenLine(id: UUID(), orderId: b, itemName: "Z", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .inPreparazione,
                        createdAt: now.addingTimeInterval(-300), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-300), tableName: "2"),
        ]
        let o = kitchenOverview(from: lines, now: now)
        #expect(o.ticketCount == 2)
        #expect(o.inviate == 1)
        #expect(o.inPreparazione == 1)
        #expect(o.pronte == 1)
        #expect(o.oldestWaitSeconds == 300)
    }
}
```

- [ ] **Step 3: Run to verify it fails**

Run: `cd Packages/KitchenDisplay && swift test`
Expected: FAIL to compile — none of the types/functions exist yet.

- [ ] **Step 4: Implement `WaitLevel`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/WaitLevel.swift`:

```swift
import Foundation

/// Il livello d'attesa di una riga o di un piatto, per l'escalation cromatica del
/// passe: verde finché si è nei tempi, giallo quando si accumula, rosso in ritardo.
public enum WaitLevel: Sendable, CaseIterable {
    case calmo   // verde
    case attesa  // giallo
    case ritardo // rosso
}

/// Le soglie d'attesa in secondi. Default sensati per una cucina; restano un
/// parametro così una postazione potrà tararli senza toccare la logica.
public struct WaitThresholds: Sendable, Equatable {
    public let warning: TimeInterval
    public let late: TimeInterval

    public init(warning: TimeInterval = 8 * 60, late: TimeInterval = 15 * 60) {
        self.warning = warning
        self.late = late
    }

    public static let standard = WaitThresholds()
}

public extension WaitLevel {
    /// Il livello dati i secondi d'attesa. Sulla soglia si scatta subito al livello
    /// successivo (>=), così "15 minuti netti" è già rosso.
    static func of(ageSeconds: TimeInterval, thresholds: WaitThresholds = .standard) -> WaitLevel {
        if ageSeconds >= thresholds.late { return .ritardo }
        if ageSeconds >= thresholds.warning { return .attesa }
        return .calmo
    }
}
```

- [ ] **Step 5: Implement `OrderLineStatus.next`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/LineStatus+Next.swift`:

```swift
import EMCore

public extension OrderLineStatus {
    /// Lo stato successivo con un tap al passe: `inviata → in preparazione → pronta
    /// → servita`. `servita` è il capolinea e toglie la riga dalla board.
    ///
    /// Lo schema non ha uno stato "ritirata al passe" separato: qui `pronta → servita`
    /// vale come ritiro, l'unico modo per liberare la board di una riga fatta.
    /// - Returns: Il prossimo stato, o `nil` se è già `servita`.
    var next: OrderLineStatus? {
        switch self {
        case .inviata: .inPreparazione
        case .inPreparazione: .pronta
        case .pronta: .servita
        case .servita: nil
        }
    }
}
```

- [ ] **Step 6: Implement `KitchenTicket`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenTicket.swift`:

```swift
import Foundation
import EMCore

/// Un "ticket" del passe: le righe vive di un singolo ordine — la colonna che il
/// cuoco legge nella vista a ticket.
public struct KitchenTicket: Identifiable, Sendable, Equatable {
    /// L'``EMCore/Order`` di appartenenza: è la chiave del raggruppamento.
    public let id: UUID
    public let tableName: String?
    public let channel: OrderChannel
    /// L'apertura dell'ordine, per l'età del ticket.
    public let openedAt: Date
    /// Le righe, per portata e poi creazione.
    public let lines: [KitchenLine]

    public init(id: UUID, tableName: String?, channel: OrderChannel,
                openedAt: Date, lines: [KitchenLine]) {
        self.id = id
        self.tableName = tableName
        self.channel = channel
        self.openedAt = openedAt
        self.lines = lines
    }
}

/// Raggruppa le righe vive in ticket per ordine — i più vecchi prima — e dentro
/// ogni ticket ordina per portata e poi per creazione.
public func kitchenTickets(from lines: [KitchenLine]) -> [KitchenTicket] {
    Dictionary(grouping: lines, by: \.orderId).map { orderId, group in
        let sorted = group.sorted {
            $0.course != $1.course ? $0.course < $1.course : $0.createdAt < $1.createdAt
        }
        // group è non vuoto per costruzione di Dictionary(grouping:).
        let head = sorted[0]
        return KitchenTicket(id: orderId, tableName: head.tableName,
                             channel: head.channel, openedAt: head.orderOpenedAt,
                             lines: sorted)
    }
    .sorted { $0.openedAt < $1.openedAt }
}
```

- [ ] **Step 7: Implement `KitchenAggregate`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenAggregate.swift`:

```swift
import Foundation
import EMCore

/// Una voce della vista aggregata: quante unità dello stesso piatto (con le stesse
/// varianti) sono da fare nel reparto, e da quando aspetta la più vecchia (colore).
public struct KitchenAggregate: Identifiable, Sendable, Equatable {
    /// Chiave piatto + varianti, stabile per il diffing della lista.
    public let id: String
    public let itemName: String
    public let variants: [OrderVariant]
    public let totalQuantity: Int
    public let oldestCreatedAt: Date

    public init(id: String, itemName: String, variants: [OrderVariant],
                totalQuantity: Int, oldestCreatedAt: Date) {
        self.id = id
        self.itemName = itemName
        self.variants = variants
        self.totalQuantity = totalQuantity
        self.oldestCreatedAt = oldestCreatedAt
    }
}

/// Somma le righe per piatto + varianti (il friggitore vede "8 fritture"),
/// contando solo il lavoro ancora da fare (`inviata`/`in preparazione`). Le pronte
/// non si sommano: sono già fatte, aspettano solo il ritiro.
public func kitchenAggregates(from lines: [KitchenLine]) -> [KitchenAggregate] {
    func key(_ l: KitchenLine) -> String {
        let v = l.variants
            .map { "\($0.name):\($0.priceDeltaCents)" }
            .sorted()
            .joined(separator: "|")
        return "\(l.itemName)#\(v)"
    }

    let todo = lines.filter { $0.status == .inviata || $0.status == .inPreparazione }
    return Dictionary(grouping: todo, by: key).map { key, group in
        KitchenAggregate(
            id: key,
            itemName: group[0].itemName,
            variants: group[0].variants,
            totalQuantity: group.reduce(0) { $0 + $1.quantity },
            oldestCreatedAt: group.map(\.createdAt).min()!  // group non vuoto
        )
    }
    .sorted { $0.oldestCreatedAt < $1.oldestCreatedAt }
}
```

- [ ] **Step 8: Implement `KitchenOverview`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenOverview.swift`:

```swift
import Foundation
import EMCore

/// La barra di riepilogo sempre visibile — la correzione della lamentela n.1 sui
/// KDS concorrenti (spec §12): quanti ticket aperti, l'attesa del più vecchio, il
/// conteggio per stato. Non si perde mai il polso del passe scorrendo.
public struct KitchenOverview: Sendable, Equatable {
    public let ticketCount: Int
    public let oldestWaitSeconds: TimeInterval
    public let inviate: Int
    public let inPreparazione: Int
    public let pronte: Int

    public init(ticketCount: Int, oldestWaitSeconds: TimeInterval,
                inviate: Int, inPreparazione: Int, pronte: Int) {
        self.ticketCount = ticketCount
        self.oldestWaitSeconds = oldestWaitSeconds
        self.inviate = inviate
        self.inPreparazione = inPreparazione
        self.pronte = pronte
    }
}

/// Calcola il riepilogo dalle righe vive a un dato istante.
public func kitchenOverview(from lines: [KitchenLine], now: Date) -> KitchenOverview {
    let orders = Set(lines.map(\.orderId))
    let oldest = lines.map { now.timeIntervalSince($0.createdAt) }.max() ?? 0
    func count(_ s: OrderLineStatus) -> Int { lines.filter { $0.status == s }.count }
    return KitchenOverview(
        ticketCount: orders.count,
        oldestWaitSeconds: max(0, oldest),
        inviate: count(.inviata),
        inPreparazione: count(.inPreparazione),
        pronte: count(.pronta))
}
```

- [ ] **Step 9: Run the tests to verify they pass**

Run: `cd Packages/KitchenDisplay && swift test`
Expected: PASS (all four suites).

- [ ] **Step 10: Commit**

```bash
git add Packages/KitchenDisplay/Package.swift Packages/KitchenDisplay/Sources Packages/KitchenDisplay/Tests
git commit -m "feat(kds): package KitchenDisplay — logica pura (escalation, ticket, aggregata, riepilogo)"
```

---

### Task 4: KitchenDisplay — `KitchenBoard` observable model

**Files:**
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoard.swift`
- Create: `Packages/KitchenDisplay/Tests/KitchenDisplayTests/KitchenBoardIntegrationTests.swift`
- Modify: `scripts/verify.sh` (run KitchenDisplay integration tests under `EM_IT`)

**Interfaces:**
- Consumes: `EMCore.OrderRepository` (`activeKitchenLines`, `advanceLine` — Task 2), `EMCore.RealtimeObserver`, `EMCore.SupabaseClient`, `WaitThresholds`, `OrderLineStatus.next`, the grouping functions (Task 3).
- Produces: `@MainActor @Observable final class KitchenBoard` with `init(client:department:thresholds:)`, `lines: [KitchenLine]`, `arrivals: Int`, `department`, `thresholds`, `func load()`, `func start()`, `func stop()`, `func advance(_:)`, and derived `tickets`, `aggregates`, `overview(now:)`.

- [ ] **Step 1: Write the failing integration test**

Create `Packages/KitchenDisplay/Tests/KitchenDisplayTests/KitchenBoardIntegrationTests.swift`:

```swift
import Foundation
import Testing
import EMCore
@testable import KitchenDisplay

let kitchenIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: kitchenIntegrationEnabled), .serialized)
@MainActor
struct KitchenBoardIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "sala1@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsDepartmentWorkAndClearsOnAdvanceToServed() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = OrderRepository(client: client)
        let submitted = try await repo.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let line = try #require(submitted.first)

        let board = KitchenBoard(client: client, department: line.department)
        await board.load()
        #expect(board.lines.contains { $0.id == line.id })
        #expect(board.tickets.contains { $0.id == line.orderId })

        // Tre tap: inviata -> in preparazione -> pronta -> servita (esce dalla board).
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(board.lines.first { $0.id == line.id }?.status == .inPreparazione)
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(board.lines.first { $0.id == line.id }?.status == .pronta)
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(!board.lines.contains { $0.id == line.id })

        try await repo.closeOrder(line.orderId)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd Packages/KitchenDisplay && EM_IT=1 swift test --filter loadsDepartmentWorkAndClearsOnAdvanceToServed`
Expected: FAIL to compile — `KitchenBoard` does not exist.

- [ ] **Step 3: Implement `KitchenBoard`**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoard.swift`:

```swift
import Foundation
import Observation
import EMCore

/// Il modello del Kitchen Display di un reparto: carica le righe vive, resta in
/// ascolto su Realtime e le tiene fresche, avanza lo stato con un tap.
///
/// A ogni cambiamento su `order_lines` ricarica l'intera lista del reparto: il set
/// di un reparto è piccolo e la query è indicizzata su `(department, status)`,
/// quindi non vale la pena applicare i delta a mano (e sbagliarli).
@MainActor
@Observable
public final class KitchenBoard {
    /// Le righe vive del reparto, dalla più vecchia.
    public private(set) var lines: [KitchenLine] = []
    /// `true` durante una lettura.
    public private(set) var isLoading = false
    /// Cresce a ogni nuova riga comparsa dopo la prima lettura: la view ci
    /// aggancia il suono di "nuova comanda".
    public private(set) var arrivals = 0

    public let department: String
    public let thresholds: WaitThresholds

    private let repo: OrderRepository
    private let observer: RealtimeObserver
    private var pump: Task<Void, Never>?

    public init(client: SupabaseClient, department: String,
                thresholds: WaitThresholds = .standard) {
        self.department = department
        self.thresholds = thresholds
        self.repo = OrderRepository(client: client)
        self.observer = RealtimeObserver(client: client)
    }

    /// Prima lettura (o refresh manuale).
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        if let fresh = try? await repo.activeKitchenLines(department: department) {
            apply(fresh)
        }
    }

    /// Carica e poi ascolta Realtime: a ogni cambio riga ricarica il reparto.
    /// Il `Task` creato qui eredita l'isolamento `@MainActor`, quindi `apply` è
    /// sempre sul main actor.
    public func start() async {
        await load()
        guard let stream = try? await observer.changes(table: "order_lines") else { return }
        pump = Task { [weak self] in
            for await _ in stream {
                guard let self else { return }
                if let fresh = try? await self.repo.activeKitchenLines(department: self.department) {
                    self.apply(fresh)
                }
            }
        }
    }

    /// Ferma l'ascolto e libera il canale. Idempotente.
    public func stop() async {
        pump?.cancel()
        pump = nil
        await observer.stop()
    }

    /// Un tap al passe: porta la riga allo stato successivo e ricarica. `servita`
    /// la toglie dalla board.
    public func advance(_ line: KitchenLine) async {
        guard let next = line.status.next else { return }
        try? await repo.advanceLine(line.id, to: next)
        if let fresh = try? await repo.activeKitchenLines(department: department) {
            apply(fresh)
        }
    }

    private func apply(_ fresh: [KitchenLine]) {
        let known = Set(lines.map(\.id))
        let newOnes = fresh.filter { !known.contains($0.id) }
        // Solo dopo la prima lettura: il carico iniziale non è un "arrivo".
        if !lines.isEmpty, !newOnes.isEmpty { arrivals += newOnes.count }
        lines = fresh
    }

    /// I ticket (uno per ordine), i più vecchi prima.
    public var tickets: [KitchenTicket] { kitchenTickets(from: lines) }
    /// Il lavoro aggregato per piatto.
    public var aggregates: [KitchenAggregate] { kitchenAggregates(from: lines) }
    /// Il riepilogo a un dato istante.
    public func overview(now: Date) -> KitchenOverview { kitchenOverview(from: lines, now: now) }
}
```

- [ ] **Step 4: Run the integration test to verify it passes**

Run: `cd Packages/KitchenDisplay && EM_IT=1 swift test --filter loadsDepartmentWorkAndClearsOnAdvanceToServed`
Expected: PASS. (Local Supabase must be up.)

> The Realtime `start()` pump is thin glue over `RealtimeObserver`, already integration-tested in EMCore (`RealtimeIntegrationTests`); it is not re-tested here to avoid a timing-flaky test. `load` + `advance` (deterministic) are what this suite locks down.

- [ ] **Step 5: Wire KitchenDisplay integration tests into verify.sh**

In `scripts/verify.sh`, in the `EM_IT` block, after the existing EMCore integration line, add:

```bash
  echo "== Integration tests =="
  (cd Packages/EMCore && EM_IT=1 swift test)
  (cd Packages/KitchenDisplay && EM_IT=1 swift test)
```

- [ ] **Step 6: Commit**

```bash
git add Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoard.swift \
        Packages/KitchenDisplay/Tests/KitchenDisplayTests/KitchenBoardIntegrationTests.swift \
        scripts/verify.sh
git commit -m "feat(kds): KitchenBoard osservabile — load, Realtime, avanzamento stato"
```

---

### Task 5: KitchenDisplay — SwiftUI views

**Files:**
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/WaitLevel+Color.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenViews.swift`
- Create: `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoardView.swift`

**Interfaces:**
- Consumes: `KitchenBoard`, `KitchenTicket`, `KitchenAggregate`, `KitchenOverview`, `WaitLevel`, `WaitThresholds`, `EMCore.KitchenLine` (+ `KitchenLine.previewList`).
- Produces: `public struct KitchenBoardView: View` with `init(client:department:thresholds:)`; internal `KitchenOverviewBar`, `KitchenTicketBoard`, `KitchenAggregateBoard`; `WaitLevel.color`.

- [ ] **Step 1: Colour mapping**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/WaitLevel+Color.swift`:

```swift
import SwiftUI

public extension WaitLevel {
    /// Il colore dell'escalation: verde in tempo, giallo in accumulo, rosso in ritardo.
    var color: Color {
        switch self {
        case .calmo: .green
        case .attesa: .yellow
        case .ritardo: .red
        }
    }
}
```

- [ ] **Step 2: Overview bar + boards + rows**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenViews.swift`:

```swift
import SwiftUI
import EMCore

/// "3m 05s" o "45s": l'attesa in forma compatta.
func waitText(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds))
    let m = total / 60, s = total % 60
    return m > 0 ? "\(m)m \(String(format: "%02d", s))s" : "\(s)s"
}

/// La barra di riepilogo, sempre in cima: ticket aperti, attesa più vecchia,
/// conteggio per stato.
struct KitchenOverviewBar: View {
    let overview: KitchenOverview
    var body: some View {
        HStack(spacing: 16) {
            Label("\(overview.ticketCount)", systemImage: "rectangle.stack")
            Label(waitText(overview.oldestWaitSeconds), systemImage: "clock")
                .monospacedDigit()
            Spacer()
            Text("\(overview.inviate) inviate · \(overview.inPreparazione) in corso · \(overview.pronte) pronte")
                .foregroundStyle(.secondary)
        }
        .font(.headline)
        .padding()
        .background(.bar)
    }
}

/// La vista a ticket: una colonna per ordine, scroll orizzontale.
struct KitchenTicketBoard: View {
    let tickets: [KitchenTicket]
    let now: Date
    let thresholds: WaitThresholds
    let onTap: (KitchenLine) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(tickets) { ticket in
                    KitchenTicketColumn(ticket: ticket, now: now,
                                        thresholds: thresholds, onTap: onTap)
                }
            }
            .padding()
        }
        .overlay {
            if tickets.isEmpty {
                ContentUnavailableView("Nessuna comanda", systemImage: "checkmark.circle")
            }
        }
    }
}

struct KitchenTicketColumn: View {
    let ticket: KitchenTicket
    let now: Date
    let thresholds: WaitThresholds
    let onTap: (KitchenLine) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(ticket.tableName.map { "Tavolo \($0)" }
                     ?? ticket.channel.rawValue.capitalized)
                    .font(.headline)
                Spacer()
                Text(waitText(now.timeIntervalSince(ticket.openedAt)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Divider()
            ForEach(ticket.lines) { line in
                Button { onTap(line) } label: {
                    KitchenLineRow(line: line, now: now, thresholds: thresholds)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .frame(width: 240, alignment: .leading)
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }
}

struct KitchenLineRow: View {
    let line: KitchenLine
    let now: Date
    let thresholds: WaitThresholds

    var body: some View {
        let level = WaitLevel.of(ageSeconds: now.timeIntervalSince(line.createdAt),
                                 thresholds: thresholds)
        HStack(alignment: .top) {
            Text("\(line.quantity)×").monospacedDigit().bold()
            VStack(alignment: .leading, spacing: 2) {
                Text(line.itemName).strikethrough(line.status == .pronta)
                if !line.variants.isEmpty {
                    Text(line.variants.map(\.name).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = line.note, !note.isEmpty {
                    Text(note).font(.caption).italic().foregroundStyle(.orange)
                }
            }
            Spacer()
            Circle().fill(level.color).frame(width: 12, height: 12)
        }
        .padding(6)
        .background(line.status == .inPreparazione ? Color.blue.opacity(0.12) : .clear)
    }
}

/// La vista aggregata: "8× Frittura", il piatto più vecchio in cima.
struct KitchenAggregateBoard: View {
    let aggregates: [KitchenAggregate]
    let now: Date
    let thresholds: WaitThresholds

    var body: some View {
        List(aggregates) { agg in
            let level = WaitLevel.of(ageSeconds: now.timeIntervalSince(agg.oldestCreatedAt),
                                     thresholds: thresholds)
            HStack {
                Text("\(agg.totalQuantity)×").font(.title2).bold().monospacedDigit()
                VStack(alignment: .leading) {
                    Text(agg.itemName).font(.headline)
                    if !agg.variants.isEmpty {
                        Text(agg.variants.map(\.name).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Circle().fill(level.color).frame(width: 14, height: 14)
            }
        }
        .overlay {
            if aggregates.isEmpty {
                ContentUnavailableView("Niente da preparare", systemImage: "checkmark.circle")
            }
        }
    }
}

#if DEBUG
#Preview("Ticket") {
    KitchenTicketBoard(tickets: kitchenTickets(from: KitchenLine.previewList),
                       now: Date(), thresholds: .standard) { _ in }
}

#Preview("Aggregata") {
    KitchenAggregateBoard(aggregates: kitchenAggregates(from: KitchenLine.previewList),
                          now: Date(), thresholds: .standard)
}

#Preview("Riepilogo") {
    KitchenOverviewBar(overview: kitchenOverview(from: KitchenLine.previewList, now: Date()))
}
#endif
```

- [ ] **Step 3: Top-level board view**

Create `Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoardView.swift`:

```swift
import SwiftUI
import EMCore
#if canImport(AudioToolbox)
import AudioToolbox
#endif

/// La schermata del passe per un reparto: barra di riepilogo sempre in cima,
/// interruttore ticket/aggregata, e la board che si aggiorna da sola via Realtime.
/// Un `TimelineView` la ridisegna ogni secondo così l'escalation cromatica avanza
/// senza timer manuali.
public struct KitchenBoardView: View {
    @State private var board: KitchenBoard
    @State private var mode: Mode = .ticket
    private let thresholds: WaitThresholds

    enum Mode: String, CaseIterable, Identifiable {
        case ticket, aggregata
        var id: String { rawValue }
    }

    public init(client: SupabaseClient, department: String,
                thresholds: WaitThresholds = .standard) {
        _board = State(initialValue: KitchenBoard(client: client, department: department,
                                                  thresholds: thresholds))
        self.thresholds = thresholds
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 0) {
                KitchenOverviewBar(overview: board.overview(now: context.date))
                Picker("Vista", selection: $mode) {
                    Text("Ticket").tag(Mode.ticket)
                    Text("Per piatto").tag(Mode.aggregata)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                switch mode {
                case .ticket:
                    KitchenTicketBoard(tickets: board.tickets, now: context.date,
                                       thresholds: thresholds) { line in
                        Task { await board.advance(line) }
                    }
                case .aggregata:
                    KitchenAggregateBoard(aggregates: board.aggregates, now: context.date,
                                          thresholds: thresholds)
                }
            }
        }
        .navigationTitle("Cucina · \(board.department)")
        .task { await board.start() }
        .onDisappear { Task { await board.stop() } }
        .onChange(of: board.arrivals) { _, _ in
            #if canImport(AudioToolbox)
            AudioServicesPlaySystemSound(1007)   // "Tock": nuova comanda al passe
            #endif
        }
    }
}
```

- [ ] **Step 4: Build the package and confirm previews compile**

Run: `cd Packages/KitchenDisplay && swift build`
Expected: build succeeds. (SwiftUI views have no unit tests — the `#Preview`s are the visual check, per the repo convention.)

- [ ] **Step 5: Run the package test suite (no regressions)**

Run: `cd Packages/KitchenDisplay && swift test`
Expected: PASS (pure-logic suites; integration skipped without `EM_IT`).

- [ ] **Step 6: Commit**

```bash
git add Packages/KitchenDisplay/Sources/KitchenDisplay/WaitLevel+Color.swift \
        Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenViews.swift \
        Packages/KitchenDisplay/Sources/KitchenDisplay/KitchenBoardView.swift
git commit -m "feat(kds): viste ticket + aggregata con barra riepilogo e escalation cromatica"
```

---

### Task 6: App composition — render the KDS for the `cucina` role

**Files:**
- Modify: `project.yml` (add `KitchenDisplay` wherever `OrderTaking` appears — local packages + app target dependencies)
- Modify: `App/RoleShellView.swift` (import `KitchenDisplay`; replace the `.cucina` placeholder)

**Interfaces:**
- Consumes: `KitchenDisplay.KitchenBoardView`, `EMCore.Station.department`.
- Produces: the running app showing the live board on a `cucina` station.

- [ ] **Step 1: Register the package in the Xcode project**

In `project.yml`, add `KitchenDisplay` next to every place `OrderTaking` is listed (the local `packages:` map and the app target's `dependencies:`), mirroring `OrderTaking`'s exact key shape, e.g.:

```yaml
packages:
  # …existing…
  KitchenDisplay:
    path: Packages/KitchenDisplay
```

and under the app target:

```yaml
    dependencies:
      # …existing…
      - package: KitchenDisplay
```

Then regenerate:

```bash
xcodegen generate
```

- [ ] **Step 2: Wire the view into the role shell**

In `App/RoleShellView.swift`, add the import at the top (next to the other package imports):

```swift
import KitchenDisplay
```

Then, in `content(for:)`, replace the placeholder line:

```swift
        case .cucina: ComingSoonView(title: "Cucina")
```

with:

```swift
        case .cucina:
            KitchenBoardView(client: model.client,
                             department: station.department ?? "cucina")
```

- [ ] **Step 3: Build the app**

Run:
```bash
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 4: Full verification**

Run: `EM_IT=1 ./scripts/verify.sh`
Expected: `VERIFY OK` — all package tests, app build, DB harnesses (incl. `KITCHEN DB OK`), and integration suites (EMCore + KitchenDisplay) green. (Needs Docker/Supabase up.)

- [ ] **Step 5: Manual smoke on the simulator (honest limit)**

Boot the `iPad Pro 11-inch (M4)` simulator, run the app configured as a `cucina` station, submit a comanda from another station (or via `submit_order`), and confirm it appears on the board, the overview bar counts it, colours escalate, and a tap advances/clears it. `simctl io` can't inject taps; a full automated UI check would need a temporary XCUITest harness (as Piano 1 Task 9 did) — the underlying behaviour is covered by the integration + pure-logic tests; the pixels are a manual check.

- [ ] **Step 6: Commit**

```bash
git add project.yml App/RoleShellView.swift
git commit -m "feat(app): il ruolo cucina mostra il Kitchen Display live"
```

---

## Completion checklist

- [ ] Ogni Task 1–6 ha commit e review task-scoped pulita.
- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (incl. `KITCHEN DB OK` e le due suite di integrazione).
- [ ] La board filtra per reparto, si aggiorna via Realtime (< 1 s), ha le due viste (ticket + aggregata), l'escalation cromatica e la **barra di riepilogo sempre visibile**.
- [ ] Un tap avanza lo stato; `pronta → servita` libera la board.
- [ ] Aggiornare `.superpowers/sdd/progress.md`: Piano 4 da "DA FARE" a "CHIUSO", con i neo trovati eseguendo davvero.

## Out of scope (dichiarato, non è debito nascosto)

- **Richiami portata** ("via i secondi del 12"): è un evento OrderTaking→KDS; richiede toccare anche `OrderTaking` (Piano 3, già fuso) e un canale di segnalazione. Si aggiunge quando serve il gesto in sala.
- **Coda ordini programmati / delivery**: dipende dal canale `delivery` che entra col Piano 8 (Deliverect). Le righe `delivery` compaiono già in `kitchen_lines`; una sezione dedicata si fa lì.
- **Soglie escalation da UI**: `WaitThresholds` è già parametrico; manca solo la persistenza per-postazione, rimandata finché il titolare non chiede tarature diverse per reparto.
- **Theming EMDesignSystem** della board: colori di sistema per ora; si passa ai token del design system quando si fa il giro Liquid Glass sui moduli.
