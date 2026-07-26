# Magazzino / Inventory (Piano 6) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `InventoryManager` package — scan-first stock: load products by barcode, carico in two taps (quantità + scadenza), a colour-coded expiry view, an auto-generated shopping list under the minimum threshold, and **automatic recipe-based scarico**: every submitted order line depletes its ingredients per `recipe_items`, on every channel.

**Architecture:** New tables `products`, `stock_movements` (movements with lot + expiry; positive = carico, negative = scarico) and `recipe_items` (distinta base). Giacenze, scadenze and lista-spesa are **queries** (views), not stored counters — the truth is the sum of movements. The auto-scarico is a Postgres `AFTER INSERT` trigger on `order_lines` (fires inside the existing `submit_order` definer context, so it works for sala/asporto/delivery alike; a dish with no `recipe_items` simply depletes nothing). The camera barcode reader (VisionKit, iOS-only) lives in the App and is injected into the package as an `EMHardwareKit.BarcodeSource`, so the package's logic is pure and testable on macOS.

**Tech Stack:** Swift 6 / SwiftUI, Swift Testing, supabase-swift (PostgREST), local Supabase for DB checks via `docker exec`, `EMHardwareKit.BarcodeSource`, VisionKit `DataScannerViewController`.

## Global Constraints

- **Packages target `[.iOS("27.0"), .macOS("27.0")]`**, `defaultLocalization: "it"` (see Task 6 for strings); Swift 6 strict concurrency. `InventoryManager` depends only on `EMCore`, `EMHardwareKit`, `EMDesignSystem`; feature packages never import each other. (spec §4)
- **Quantities are `numeric`** (kg/l/pz with fractions) — decode as `Double`; never assume integers. Movements sum **exactly** to the giacenza (no rounding).
- **Giacenze/scadenze/lista-spesa are queries, not tables** (spec §5): the only writes are `products` rows and `stock_movements` rows.
- **Auto-scarico must be silent-safe**: a dish with no recipe depletes nothing (no error); it fires for every `order_lines` insert regardless of `channel`. Never block a comanda because of stock. (spec §5 flusso 4)
- **Domain language is Italian** — types, copy, commit messages (`giacenza`, `carico`, `scarico`, `scadenza`, `lotto`, `lista della spesa`).
- **Tests are Swift Testing**; integration suites gate on `EM_IT`, login `admin@dev.local` / `dev-password` (an `admin`-role station — confirm in `supabase/seed.sql`). DB checks are bash harnesses via `docker exec … psql`, wrapped in `begin; … rollback;`. `supabase migration up` applies a new migration without a reset.
- **VisionKit is iOS-only** — the camera `BarcodeSource` lives in the App target behind `#if canImport(VisionKit)`; the package only ever sees the `BarcodeSource` protocol.

---

### Task 1: Schema — `products`, `stock_movements`, `recipe_items`, auto-scarico, views

**Files:**
- Create: `supabase/migrations/00008_inventory.sql`
- Create: `scripts/check_inventory_db.sh`
- Modify: `scripts/verify.sh` (EM_IT block)
- Modify: `supabase/seed.sql` (a couple of products + one recipe, so the harness/integration have data — see Step 3)

**Interfaces:**
- Consumes: `menu_items`, `order_lines`, `submit_order`, `staff`, `station_role()`.
- Produces:
  - `products(id, barcode text unique, name, unit text, min_stock numeric not null default 0, created_at)`.
  - `stock_movements(id, product_id, quantity numeric not null, lot text, expiry date, kind text check in ('carico','scarico','rettifica'), order_line_id uuid, staff_id, created_at)`.
  - `recipe_items(id, menu_item_id, product_id, quantity numeric>0, unique(menu_item_id, product_id))`.
  - trigger `order_lines_apply_recipe` (AFTER INSERT) → recipe-based scarico movements.
  - views `product_stock(product_id, name, barcode, unit, min_stock, giacenza)`, `expiring_lots(id, product_id, name, quantity, lot, expiry)`, `shopping_list(product_id, name, unit, min_stock, giacenza)`.
  - RPC `record_movement(p_product_id uuid, p_quantity numeric, p_lot text, p_expiry date, p_kind text, p_staff_id uuid) returns uuid` (role `admin`; manual carico/scarico/rettifica).

- [ ] **Step 1: Write the failing harness**

Create `scripts/check_inventory_db.sh`:

```bash
#!/bin/bash
set -euo pipefail
CONTAINER="${SUPABASE_DB_CONTAINER:-supabase_db_easymanager}"
if [ -z "$(docker ps -q --filter "name=^${CONTAINER}$")" ]; then
  echo "ERROR: container '$CONTAINER' non in esecuzione." >&2; exit 1
fi
db_query() { docker exec -i "$CONTAINER" psql -U postgres -d postgres -tAc "$1"; }
assert() {
  local expected="$1" label="$2" sql="$3" actual
  actual="$(db_query "$sql")"
  if [ "$actual" != "$expected" ]; then
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert f "authenticated non inserisce movimenti direttamente" \
  "select has_table_privilege('authenticated','stock_movements','insert')"
assert t "record_movement usa security definer" \
  "select prosecdef from pg_proc where oid='public.record_movement(uuid,numeric,text,date,text,uuid)'::regprocedure"

# Lo scarico automatico per ricetta scarica gli ingredienti quando si invia una comanda.
assert_sql_succeeds "submit_order scarica la ricetta; piatto senza ricetta non tocca il magazzino" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"sala\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_prod uuid; v_before numeric; v_after numeric; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  -- Margherita ha una ricetta di seed (vedi seed.sql): scarica farina.
  select id into v_item from menu_items where name='Margherita';
  select product_id into v_prod from recipe_items where menu_item_id=v_item limit 1;
  select giacenza into v_before from product_stock where product_id=v_prod;

  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));

  select giacenza into v_after from product_stock where product_id=v_prod;
  if v_after >= v_before then raise exception 'scarico ricetta non applicato (prima % dopo %)', v_before, v_after; end if;
end
\$\$;
rollback;"

echo "INVENTORY DB OK"
```
Then `chmod +x scripts/check_inventory_db.sh`.

- [ ] **Step 2: Run it to verify it fails**

Run: `./scripts/check_inventory_db.sh`
Expected: FAIL — the tables/RPC don't exist.

- [ ] **Step 3: Write the migration**

Create `supabase/migrations/00008_inventory.sql`:

```sql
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
revoke insert, update, delete on stock_movements from anon, authenticated; -- solo via RPC/trigger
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
-- recipe_items non genera righe: nessun errore, nessuno scarico.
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
  if p_quantity = 0 then raise exception 'quantità nulla' using errcode = '23514'; end if;
  insert into stock_movements (product_id, quantity, lot, expiry, kind, staff_id)
    values (p_product_id, p_quantity, p_lot, p_expiry, p_kind, p_staff_id)
    returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function record_movement(uuid,numeric,text,date,text,uuid) from public, anon;
grant execute on function record_movement(uuid,numeric,text,date,text,uuid) to authenticated;

-- Giacenza = somma dei movimenti. Query, non contatore.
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
```

Then add to `supabase/seed.sql` (after the menu_items seed): a couple of products, a min-stock, and one recipe so `Margherita` depletes `Farina`:

```sql
insert into products (barcode, name, unit, min_stock) values
  ('8001234567890', 'Farina', 'kg', 5),
  ('8009876543210', 'Pomodoro', 'kg', 3);
insert into recipe_items (menu_item_id, product_id, quantity)
select mi.id, p.id, 0.2 from menu_items mi, products p
  where mi.name = 'Margherita' and p.name = 'Farina';
-- un carico iniziale così la giacenza parte sopra zero
insert into stock_movements (product_id, quantity, kind, expiry)
select id, 10, 'carico', current_date + 20 from products where name = 'Farina';
```

- [ ] **Step 4: Apply and run the harness**

Run: `supabase migration up && ./scripts/check_inventory_db.sh` (if you edited `seed.sql`, use `supabase db reset` instead of `migration up`, then the harness).
Expected: `INVENTORY DB OK`.

- [ ] **Step 5: Wire into verify.sh**

In `scripts/verify.sh`, EM_IT block after the payments harness:

```bash
  echo "== Payments DB harness =="
  ./scripts/check_payments_db.sh
  echo "== Inventory DB harness =="
  ./scripts/check_inventory_db.sh
```

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00008_inventory.sql scripts/check_inventory_db.sh scripts/verify.sh supabase/seed.sql
git commit -m "feat(db): magazzino — products/stock_movements/recipe_items, scarico automatico, viste"
```

---

### Task 2: EMCore — inventory models + `InventoryRepository`

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/InventoryModels.swift`
- Create: `Packages/EMCore/Sources/EMCore/InventoryRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/InventoryRepositoryIntegrationTests.swift`

**Interfaces:**
- Produces:
  - `struct ProductStock: Codable, Sendable, Identifiable { id (product_id), name, barcode:String?, unit, minStock:Double, giacenza:Double }`.
  - `struct ExpiringLot: Codable, Sendable, Identifiable { id, productId, name, quantity:Double, lot:String?, expiry:Date }`.
  - `struct ShoppingItem: Codable, Sendable, Identifiable { id (product_id), name, unit, minStock:Double, giacenza:Double }`.
  - `enum MovementKind: String, Codable { case carico, scarico, rettifica }`.
  - `struct InventoryRepository { init(client:); func stock() -> [ProductStock]; func productBy(barcode:) -> ProductStock?; func createProduct(barcode:name:unit:minStock:) -> UUID; func recordMovement(productId:quantity:lot:expiry:kind:staffId:) -> UUID; func expiring() -> [ExpiringLot]; func shoppingList() -> [ShoppingItem] }`.

- [ ] **Step 1: Write the failing integration test**

Create `Packages/EMCore/Tests/EMCoreTests/InventoryRepositoryIntegrationTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct InventoryRepositoryIntegrationTests {
    func loggedAdmin() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func caricoRaisesGiacenzaAndBarcodeLookupWorks() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        let farina = try #require(try await repo.productBy(barcode: "8001234567890"))
        let before = farina.giacenza
        _ = try await repo.recordMovement(productId: farina.id, quantity: 3, lot: "L1",
            expiry: nil, kind: .carico, staffId: nil)
        let after = try #require(try await repo.stock().first { $0.id == farina.id })
        #expect(after.giacenza == before + 3)
    }

    @Test func shoppingListHasProductsUnderThreshold() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        // Pomodoro parte a giacenza 0 (nessun carico di seed) e min_stock 3 -> in lista.
        #expect(try await repo.shoppingList().contains { $0.name == "Pomodoro" })
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter caricoRaisesGiacenzaAndBarcodeLookupWorks`
Expected: FAIL to compile — `InventoryRepository` etc. missing.

- [ ] **Step 3: Add the models**

Create `Packages/EMCore/Sources/EMCore/InventoryModels.swift`:

```swift
import Foundation

/// Il tipo di movimento di magazzino.
public enum MovementKind: String, Codable, Sendable, CaseIterable {
    case carico, scarico, rettifica
}

/// La giacenza di un prodotto: anagrafica più la somma dei movimenti (vista `product_stock`).
public struct ProductStock: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID          // product_id
    public let name: String
    public let barcode: String?
    public let unit: String
    public let minStock: Double
    public let giacenza: Double
    enum CodingKeys: String, CodingKey {
        case name, barcode, unit, giacenza
        case id = "product_id"
        case minStock = "min_stock"
    }
}

/// Un lotto in scadenza (vista `expiring_lots`).
public struct ExpiringLot: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let productId: UUID
    public let name: String
    public let quantity: Double
    public let lot: String?
    public let expiry: Date
    enum CodingKeys: String, CodingKey {
        case id, name, quantity, lot, expiry
        case productId = "product_id"
    }
}

/// Una voce della lista della spesa (vista `shopping_list`).
public struct ShoppingItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID          // product_id
    public let name: String
    public let unit: String
    public let minStock: Double
    public let giacenza: Double
    enum CodingKeys: String, CodingKey {
        case name, unit, giacenza
        case id = "product_id"
        case minStock = "min_stock"
    }
}
```

- [ ] **Step 4: Write `InventoryRepository`**

Create `Packages/EMCore/Sources/EMCore/InventoryRepository.swift`:

```swift
import Foundation
import Supabase

/// L'accesso al magazzino: giacenze, ricerca per barcode, movimenti, scadenze, lista spesa.
///
/// Le scritture su `stock_movements` passano da `record_movement` (solo admin); lo
/// scarico automatico per ricetta lo fa un trigger sul database quando si invia una
/// comanda, quindi non c'è un metodo per quello: succede da sé.
public struct InventoryRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// Le giacenze di tutti i prodotti, per nome.
    public func stock() async throws -> [ProductStock] {
        try await client.from("product_stock").select().order("name").execute().value
    }

    /// Il prodotto con questo barcode, se esiste.
    public func productBy(barcode: String) async throws -> ProductStock? {
        try await client.from("product_stock").select()
            .eq("barcode", value: barcode).limit(1).execute().value.first
    }

    /// Crea un prodotto in anagrafica; ritorna l'id.
    @discardableResult
    public func createProduct(barcode: String?, name: String, unit: String,
                              minStock: Double) async throws -> UUID {
        struct Row: Encodable {
            let barcode: String?; let name: String; let unit: String; let min_stock: Double
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(barcode, forKey: .barcode); try c.encode(name, forKey: .name)
                try c.encode(unit, forKey: .unit); try c.encode(min_stock, forKey: .min_stock)
            }
            enum CodingKeys: String, CodingKey { case barcode, name, unit, min_stock }
        }
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("products")
            .insert(Row(barcode: barcode, name: name, unit: unit, min_stock: minStock))
            .select("id").single().execute().value
        return created.id
    }

    /// Registra un movimento manuale (carico/scarico/rettifica); ritorna l'id.
    @discardableResult
    public func recordMovement(productId: UUID, quantity: Double, lot: String?,
                               expiry: Date?, kind: MovementKind, staffId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_product_id: UUID; let p_quantity: Double; let p_lot: String?
            let p_expiry: String?; let p_kind: String; let p_staff_id: UUID?
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(p_product_id, forKey: .p_product_id)
                try c.encode(p_quantity, forKey: .p_quantity)
                try c.encode(p_lot, forKey: .p_lot)
                try c.encode(p_expiry, forKey: .p_expiry)
                try c.encode(p_kind, forKey: .p_kind)
                try c.encode(p_staff_id, forKey: .p_staff_id)
            }
            enum CodingKeys: String, CodingKey {
                case p_product_id, p_quantity, p_lot, p_expiry, p_kind, p_staff_id
            }
        }
        let expiryStr = expiry.map { ISO8601DateFormatter.dateOnly.string(from: $0) }
        return try await client.rpc("record_movement", params: Params(
            p_product_id: productId, p_quantity: quantity, p_lot: lot,
            p_expiry: expiryStr, p_kind: kind.rawValue, p_staff_id: staffId)).execute().value
    }

    /// I lotti in scadenza, i più prossimi prima.
    public func expiring() async throws -> [ExpiringLot] {
        try await client.from("expiring_lots").select().execute().value
    }

    /// La lista della spesa (prodotti sotto soglia).
    public func shoppingList() async throws -> [ShoppingItem] {
        try await client.from("shopping_list").select().order("name").execute().value
    }
}

extension ISO8601DateFormatter {
    /// Solo la data (`date` di Postgres non ha ora): `yyyy-MM-dd`.
    static let dateOnly: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .iso8601)
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"; return f
    }()
}
```

> Note: `ISO8601DateFormatter.dateOnly` is declared as a `DateFormatter` (ISO8601DateFormatter can't emit date-only). Rename the extension target if the linter objects; the intent is a UTC `yyyy-MM-dd` formatter.

- [ ] **Step 5: Run the integration tests**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter InventoryRepositoryIntegrationTests`
Expected: PASS. Then `swift test` (no EM_IT) still green.

- [ ] **Step 6: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/InventoryModels.swift \
        Packages/EMCore/Sources/EMCore/InventoryRepository.swift \
        Packages/EMCore/Tests/EMCoreTests/InventoryRepositoryIntegrationTests.swift
git commit -m "feat(core): modelli magazzino + InventoryRepository"
```

---

### Task 3: InventoryManager package — pure expiry / shopping logic

**Files:**
- Create: `Packages/InventoryManager/Package.swift` (`defaultLocalization: "it"`, platforms `[.iOS("27.0"), .macOS("27.0")]`, deps EMCore/EMHardwareKit/EMDesignSystem)
- Create: `Packages/InventoryManager/Sources/InventoryManager/ExpiryLevel.swift`
- Create: `Packages/InventoryManager/Tests/InventoryManagerTests/ExpiryTests.swift`

**Interfaces:**
- Produces: `enum ExpiryLevel { case ok, vicina, scaduta }`, `struct ExpiryThresholds(warningDays:Int=5)`, `ExpiryLevel.of(expiry:Date, now:Date, thresholds:) -> ExpiryLevel`, `func daysToExpiry(_ expiry:Date, now:Date) -> Int`.

- [ ] **Step 1: Manifest** — mirror `Packages/Checkout/Package.swift` (with `defaultLocalization: "it"`), name `InventoryManager`, deps `EMCore`, `EMHardwareKit`, `EMDesignSystem`.

- [ ] **Step 2: Write the failing test**

Create `Packages/InventoryManager/Tests/InventoryManagerTests/ExpiryTests.swift`:

```swift
import Foundation
import Testing
@testable import InventoryManager

struct ExpiryTests {
    let now = Date(timeIntervalSince1970: 1_000_000)   // istante fisso
    @Test func classifiesByDaysToExpiry() {
        let t = ExpiryThresholds(warningDays: 5)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(-86_400), now: now, thresholds: t) == .scaduta)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(2*86_400), now: now, thresholds: t) == .vicina)
        #expect(ExpiryLevel.of(expiry: now.addingTimeInterval(10*86_400), now: now, thresholds: t) == .ok)
    }
    @Test func daysCountsWholeDays() {
        #expect(daysToExpiry(now.addingTimeInterval(3*86_400), now: now) == 3)
    }
}
```

- [ ] **Step 3: Run to verify it fails** — `cd Packages/InventoryManager && swift test` → compile failure.

- [ ] **Step 4: Implement**

Create `Packages/InventoryManager/Sources/InventoryManager/ExpiryLevel.swift`:

```swift
import Foundation

/// Il semaforo di scadenza di un lotto.
public enum ExpiryLevel: Sendable, CaseIterable { case ok, vicina, scaduta }

/// Da quanti giorni prima un lotto è "vicino" alla scadenza.
public struct ExpiryThresholds: Sendable, Equatable {
    public let warningDays: Int
    public init(warningDays: Int = 5) { self.warningDays = warningDays }
    public static let standard = ExpiryThresholds()
}

/// I giorni interi da ora alla scadenza (negativi se già scaduta).
public func daysToExpiry(_ expiry: Date, now: Date) -> Int {
    Calendar(identifier: .gregorian).dateComponents([.day],
        from: Calendar(identifier: .gregorian).startOfDay(for: now),
        to: Calendar(identifier: .gregorian).startOfDay(for: expiry)).day ?? 0
}

public extension ExpiryLevel {
    /// Rosso se scaduta (giorni < 0), giallo se entro la soglia, verde oltre.
    static func of(expiry: Date, now: Date, thresholds: ExpiryThresholds = .standard) -> ExpiryLevel {
        let d = daysToExpiry(expiry, now: now)
        if d < 0 { return .scaduta }
        if d <= thresholds.warningDays { return .vicina }
        return .ok
    }
}
```

- [ ] **Step 5: Run** — `cd Packages/InventoryManager && swift test` → PASS.
- [ ] **Step 6: Commit**

```bash
git add Packages/InventoryManager/Package.swift Packages/InventoryManager/Sources Packages/InventoryManager/Tests
git commit -m "feat(inventory): package InventoryManager — semaforo scadenze"
```

---

### Task 4: InventoryManager — scan-first `InventoryModel`

**Files:**
- Create: `Packages/InventoryManager/Sources/InventoryManager/InventoryModel.swift`
- Create: `Packages/InventoryManager/Tests/InventoryManagerTests/InventoryModelIntegrationTests.swift`
- Modify: `scripts/verify.sh` (add InventoryManager integration run)

**Interfaces:**
- Consumes: `EMCore.InventoryRepository`, `EMHardwareKit.BarcodeSource`, Task 3 logic.
- Produces: `@MainActor @Observable final class InventoryModel` with `init(client:staffId:)`, `stock`, `expiring`, `shopping`, `scanned: ProductStock?`, `func load()`, `func lookup(barcode:) async`, `func carico(productId:quantity:expiry:lot:) async`, `func createAndLoad(barcode:name:unit:minStock:) async`.

- [ ] **Step 1: Write the failing integration test**

Create `Packages/InventoryManager/Tests/InventoryManagerTests/InventoryModelIntegrationTests.swift`:

```swift
import Foundation
import Testing
import EMCore
@testable import InventoryManager

let inventoryIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: inventoryIntegrationEnabled), .serialized)
@MainActor
struct InventoryModelIntegrationTests {
    func loggedAdmin() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func scanThenCaricoRaisesGiacenza() async throws {
        let model = InventoryModel(client: try await loggedAdmin(), staffId: nil)
        await model.lookup(barcode: "8001234567890")     // Farina
        let found = try #require(model.scanned)
        let before = found.giacenza
        await model.carico(productId: found.id, quantity: 4, expiry: nil, lot: "L9")
        let after = try #require(model.stock.first { $0.id == found.id })
        #expect(after.giacenza == before + 4)
    }
}
```

- [ ] **Step 2: Run to verify it fails** — compile failure (`InventoryModel` missing).

- [ ] **Step 3: Implement**

Create `Packages/InventoryManager/Sources/InventoryManager/InventoryModel.swift`:

```swift
import Foundation
import Observation
import EMCore

/// Il modello del magazzino: giacenze, scadenze, lista spesa, e lo scan-first —
/// scansiona un barcode, trova il prodotto (o lo crei), fai un carico in due tap.
@MainActor
@Observable
public final class InventoryModel {
    public private(set) var stock: [ProductStock] = []
    public private(set) var expiring: [ExpiringLot] = []
    public private(set) var shopping: [ShoppingItem] = []
    /// L'ultimo prodotto trovato per barcode; `nil` se lo scan non corrisponde a nulla.
    public private(set) var scanned: ProductStock?
    public private(set) var lastError: String?

    private let repo: InventoryRepository
    private let staffId: UUID?

    public init(client: SupabaseClient, staffId: UUID?) {
        self.repo = InventoryRepository(client: client)
        self.staffId = staffId
    }

    public func load() async {
        do {
            stock = try await repo.stock()
            expiring = try await repo.expiring()
            shopping = try await repo.shoppingList()
        } catch { lastError = String(describing: error) }
    }

    /// Cerca un prodotto per barcode; aggiorna ``scanned``.
    public func lookup(barcode: String) async {
        do { scanned = try await repo.productBy(barcode: barcode) }
        catch { lastError = String(describing: error); scanned = nil }
    }

    /// Un carico (quantità + eventuale scadenza/lotto), poi ricarica.
    public func carico(productId: UUID, quantity: Double, expiry: Date?, lot: String?) async {
        do {
            _ = try await repo.recordMovement(productId: productId, quantity: quantity,
                lot: lot, expiry: expiry, kind: .carico, staffId: staffId)
            await load()
            scanned = stock.first { $0.id == productId }
        } catch { lastError = String(describing: error) }
    }

    /// Crea un prodotto nuovo (barcode sconosciuto) e lo rende lo ``scanned`` corrente.
    public func createAndLoad(barcode: String?, name: String, unit: String, minStock: Double) async {
        do {
            let id = try await repo.createProduct(barcode: barcode, name: name,
                unit: unit, minStock: minStock)
            await load()
            scanned = stock.first { $0.id == id }
        } catch { lastError = String(describing: error) }
    }
}
```

- [ ] **Step 4: Run the integration test** — `cd Packages/InventoryManager && EM_IT=1 swift test --filter scanThenCaricoRaisesGiacenza` → PASS.

- [ ] **Step 5: Wire verify.sh** — add `(cd Packages/InventoryManager && EM_IT=1 swift test)` after the Checkout integration line.

- [ ] **Step 6: Commit**

```bash
git add Packages/InventoryManager/Sources/InventoryManager/InventoryModel.swift \
        Packages/InventoryManager/Tests/InventoryManagerTests/InventoryModelIntegrationTests.swift scripts/verify.sh
git commit -m "feat(inventory): InventoryModel — scan-first, carico, giacenze"
```

---

### Task 5: InventoryManager — SwiftUI views

**Files:**
- Create: `Packages/InventoryManager/Sources/InventoryManager/ExpiryLevel+Color.swift`
- Create: `Packages/InventoryManager/Sources/InventoryManager/MagazzinoView.swift` (giacenze + scan button + carico sheet)
- Create: `Packages/InventoryManager/Sources/InventoryManager/ScadenzeView.swift` (semaforo)
- Create: `Packages/InventoryManager/Sources/InventoryManager/ListaSpesaView.swift`

**Interfaces:**
- Consumes: `InventoryModel`, `ExpiryLevel`, `EMCore` models, `EMHardwareKit.BarcodeSource`.
- Produces: `public struct MagazzinoView: View { init(client:staffId:scanner: (any BarcodeSource)?) }` and the two list views. The scan button starts the injected `scanner` (nil ⇒ manual barcode entry).

- [ ] **Step 1: Colour** — `ExpiryLevel+Color.swift`: `.ok → .green`, `.vicina → .yellow`, `.scaduta → .red`.
- [ ] **Step 2: `MagazzinoView`** — a `List` of `model.stock` (name, giacenza, unit; row tint red when `giacenza < minStock`); a toolbar scan button that, given a `scanner`, reads one code from `scanner.codes` and calls `model.lookup`; a carico sheet bound to `model.scanned` with a quantity field + a `DatePicker` for expiry (`.datePickerStyle`) and a Salva button calling `model.carico`. `.task { await model.load() }`. Preview with `InventoryModel` isn't possible without a client — preview the row subview with sample data instead.
- [ ] **Step 3: `ScadenzeView`** — `List(model.expiring)` with an `ExpiryLevel.of(...)` colour dot and `daysToExpiry`; `ContentUnavailableView` when empty. Drive colour refresh with `TimelineView(.periodic(from: .now, by: 3600))` (day granularity is enough).
- [ ] **Step 4: `ListaSpesaView`** — `List(model.shopping)` (name, manca `min - giacenza` unit); empty state "Niente da comprare".
- [ ] **Step 5: Build** — `cd Packages/InventoryManager && swift build && swift test` → green.
- [ ] **Step 6: Commit** — `feat(inventory): viste magazzino, scadenze a semaforo, lista spesa`.

---

### Task 6: App — camera scanner + magazzino nell'admin

**Files:**
- Modify: `project.yml` (add `InventoryManager` package; the App already links `EMHardwareKit` indirectly — add it as a direct dep if needed for `BarcodeSource`)
- Create: `App/CameraBarcodeSource.swift` (VisionKit `DataScannerViewController`, iOS-only)
- Modify: `App/RoleShellView.swift` (add `.magazzino` section for `admin`)
- Create: `App/Sections/MagazzinoSectionView.swift` (wires `MagazzinoView` with the camera scanner)
- Modify: `App/Localizable.xcstrings` + create `Packages/InventoryManager/Sources/InventoryManager/Localizable.xcstrings` (it/en for the new strings)

**Interfaces:**
- Consumes: `InventoryManager.MagazzinoView`/`ScadenzeView`/`ListaSpesaView`, `EMHardwareKit.BarcodeSource`.
- Produces: the `admin` role gets a `Magazzino` section; the scan button uses the device camera.

- [ ] **Step 1: Register the package** — add `InventoryManager` to `project.yml` (packages + app dependency), `xcodegen generate`.

- [ ] **Step 2: Camera `BarcodeSource`**

Create `App/CameraBarcodeSource.swift`:

```swift
import EMHardwareKit
#if canImport(VisionKit)
import VisionKit

/// La fotocamera come ``BarcodeSource``: un `DataScannerViewController` che emette
/// i codici letti. Vive nell'app (VisionKit è iOS-only); il pacchetto vede solo il
/// protocollo. Presentata come sheet dalla sezione magazzino.
@MainActor
final class CameraBarcodeSource: NSObject, BarcodeSource, DataScannerViewControllerDelegate {
    let codes: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    override init() {
        (codes, continuation) = AsyncStream.makeStream(of: String.self)
        super.init()
    }
    func dataScanner(_ s: DataScannerViewController, didAdd added: [RecognizedItem],
                     allItems: [RecognizedItem]) {
        for case let .barcode(b) in added { if let v = b.payloadStringValue { continuation.yield(v) } }
    }
}
#endif
```
> `BarcodeSource.codes` is `nonisolated`/`Sendable`-friendly (an `AsyncStream<String>`). If the protocol's `Sendable` conformance fights `@MainActor`, expose `codes` as a stored `let` (as above) and mark the class `@unchecked Sendable`, or present the scanner via a `UIViewControllerRepresentable` and forward codes through the continuation. Adjust to compile clean under Swift 6.

- [ ] **Step 3: Section wiring** — create `App/Sections/MagazzinoSectionView.swift` that presents `MagazzinoView(client: model.client, staffId: staff.id, scanner: CameraBarcodeSource())` with tabs/segments for Giacenze / Scadenze / Lista spesa (or a `TabView`), guarding the camera behind availability + permission.

- [ ] **Step 4: Role shell** — in `App/RoleShellView.swift` add `case magazzino = "magazzino"` (title "Magazzino", icon "shippingbox"), add to `forRole(.admin)` → `[.hardware, .menu, .personale, .magazzino, .cerca]`, and `case .magazzino: MagazzinoSectionView(...)` in `content(for:)`.

- [ ] **Step 5: Localize** — extract/author it/en for the new strings (Magazzino, Giacenze, Scadenze, Lista spesa, Carico, Quantità, Scadenza, Salva, "Niente da comprare", "manca %@ %@"…) in `App/Localizable.xcstrings` and a new `InventoryManager` catalog. Add `NSCameraUsageDescription` to `App/Info.plist` via `project.yml` info properties.

- [ ] **Step 6: Build + full verify** — `xcodegen generate && xcodebuild … build` → `** BUILD SUCCEEDED **`; then `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (incl. `INVENTORY DB OK` + the InventoryManager integration suite). Manual smoke on device/simulator: scan a barcode → carico → giacenza sale; submit a Margherita from sala → Farina scende.

- [ ] **Step 7: Commit** — `feat(app): magazzino nell'admin con scanner fotocamera`.

---

## Completion checklist

- [ ] Ogni Task 1–6 ha commit e review task-scoped pulita.
- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (incl. `INVENTORY DB OK` e la suite di integrazione InventoryManager).
- [ ] Lo scarico automatico funziona su **ogni canale**: inviando una comanda con un piatto a ricetta, la giacenza degli ingredienti scende; un piatto senza ricetta non tocca il magazzino.
- [ ] Scan-first: barcode noto → trovato; sconosciuto → crea prodotto. Carico in due tap (qty + scadenza).
- [ ] Scadenze a semaforo (verde/giallo/rosso) e lista della spesa (sotto soglia) sono viste, non contatori.
- [ ] Aggiornare `.superpowers/sdd/progress.md`: Piano 6 da "DA FARE" a "CHIUSO", con i neo trovati eseguendo davvero.

## Out of scope (dichiarato, non è debito nascosto)

- **Esaurito ↔ menù automatico**: marcare `menu_items.sold_out` quando un ingrediente finisce (e toglierlo al ricarico) è un trigger su `stock_movements` che incrocia `recipe_items`. Rimandato: interazione delicata (una giacenza a zero non sempre significa "non producibile") e il toggle manuale `set_sold_out` (Piano 1) copre già il caso. Si aggiunge quando le regole di sblocco sono chiare.
- **Depletamento FIFO per lotto** (scalare lo scarico dai lotti più vecchi, con scadenza): v1 tiene la giacenza come somma e mostra i lotti in scadenza come alert; non lega lo scarico a un lotto specifico. L'incrocio scarico↔lotto si aggiunge se serve la tracciabilità per lotto.
- **Editor ricette in-app**: `recipe_items` si popolano da seed/admin SQL per ora; un editor visuale della distinta base è un'estensione del pannello admin menù.
- **Unità di misura e conversioni**: `unit` è un'etichetta libera (pz/kg/l); niente conversioni automatiche (es. g→kg). Si aggiunge se il magazzino le richiede.
- **Lettore barcode bluetooth**: un'altra implementazione di `BarcodeSource` accanto alla fotocamera; si aggiunge come driver quando il lettore fisico è noto (§7).
