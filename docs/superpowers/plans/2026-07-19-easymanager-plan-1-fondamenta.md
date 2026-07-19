# easymanager Piano 1 — Fondamenta

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Monorepo iOS + backend Supabase con schema core, package `EMCore` (modelli, repository, coda offline, realtime, PIN) e `EMDesignSystem`, e un'app che si configura come postazione e mostra la faccia del proprio ruolo.

**Architecture:** Monorepo con app generata da XcodeGen e Swift Package locali in `Packages/`. Il cloud (Supabase) è la verità; l'app parla con Postgres via supabase-swift, riceve aggiornamenti via Realtime, e accoda le scritture quando è offline. Le postazioni sono utenti Supabase Auth con ruolo in `app_metadata`; le persone si identificano con PIN verificato server-side (RPC).

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI, Swift Testing, supabase-swift 2.x, XcodeGen, Supabase CLI (Postgres 15, RLS, pgcrypto).

## Global Constraints

- iOS **17.0** minimo; app universale iPhone/iPad (`TARGETED_DEVICE_FAMILY 1,2`).
- `swift-tools-version: 6.0` in ogni `Package.swift`; i package dichiarano anche `.macOS(.v14)` così `swift test` gira su Mac.
- Unica dipendenza esterna consentita: `supabase-swift` (solo in `EMCore`). Nessun'altra libreria.
- I feature package non si importano tra loro (spec §4). In questo piano esistono solo `EMCore` e `EMDesignSystem`; `EMDesignSystem` non dipende da nulla.
- Nomi tabelle/colonne in snake_case; i modelli Swift usano `CodingKeys` espliciti.
- Ogni commit termina con `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.
- Directory di lavoro: `/Users/zens/easymanager`.

**Prerequisiti macchina (verificarli nel Task 1, non installare a sorpresa):** Xcode 16+, `brew install xcodegen`, `brew install supabase/tap/supabase`, Docker attivo (per `supabase start`).

---

### Task 1: Scaffold del monorepo

**Files:**
- Create: `project.yml`, `App/EasyManagerApp.swift`, `App/RootView.swift`, `.gitignore`, `README.md`
- Create: `Packages/EMCore/Package.swift`, `Packages/EMCore/Sources/EMCore/EMCore.swift`, `Packages/EMCore/Tests/EMCoreTests/SmokeTests.swift`
- Create: `Packages/EMDesignSystem/Package.swift`, `Packages/EMDesignSystem/Sources/EMDesignSystem/Theme.swift`, `Packages/EMDesignSystem/Tests/EMDesignSystemTests/SmokeTests.swift`

**Interfaces:**
- Produces: struttura del monorepo; target app `EasyManager` che linka `EMCore` e `EMDesignSystem`; comando di build riproducibile.

- [ ] **Step 1: Verifica prerequisiti**

Run: `xcodegen --version && supabase --version && xcodebuild -version | head -1`
Expected: tre versioni stampate (XcodeGen 2.x, Supabase CLI 2.x, Xcode 16+). Se un comando manca, fermarsi e segnalarlo (niente install silenziose).

- [ ] **Step 2: Scrivi `.gitignore`, `project.yml`, sorgenti app minimi**

`.gitignore`:
```gitignore
*.xcodeproj
DerivedData/
.DS_Store
.build/
supabase/.temp/
```

`project.yml`:
```yaml
name: EasyManager
options:
  bundleIdPrefix: com.easymanager
packages:
  EMCore:
    path: Packages/EMCore
  EMDesignSystem:
    path: Packages/EMDesignSystem
targets:
  EasyManager:
    type: application
    platform: iOS
    deploymentTarget: "17.0"
    sources: [App]
    dependencies:
      - package: EMCore
      - package: EMDesignSystem
    settings:
      base:
        SWIFT_VERSION: "6.0"
        TARGETED_DEVICE_FAMILY: "1,2"
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_UIApplicationSceneManifest_Generation: YES
        INFOPLIST_KEY_UILaunchScreen_Generation: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.easymanager.app
```

`App/EasyManagerApp.swift`:
```swift
import SwiftUI

@main
struct EasyManagerApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}
```

`App/RootView.swift` (placeholder, sostituito nel Task 9):
```swift
import SwiftUI

struct RootView: View {
    var body: some View {
        Text("easymanager")
    }
}
```

- [ ] **Step 3: Crea i due package**

`Packages/EMCore/Package.swift`:
```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMCore", targets: ["EMCore"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0")
    ],
    targets: [
        .target(name: "EMCore", dependencies: [.product(name: "Supabase", package: "supabase-swift")]),
        .testTarget(name: "EMCoreTests", dependencies: ["EMCore"]),
    ]
)
```

`Packages/EMCore/Sources/EMCore/EMCore.swift`:
```swift
public enum EMCore {
    public static let version = "1.0.0"
}
```

`Packages/EMCore/Tests/EMCoreTests/SmokeTests.swift`:
```swift
import Testing
@testable import EMCore

@Test func packageLoads() {
    #expect(EMCore.version == "1.0.0")
}
```

`Packages/EMDesignSystem/Package.swift`:
```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMDesignSystem",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMDesignSystem", targets: ["EMDesignSystem"])],
    targets: [
        .target(name: "EMDesignSystem"),
        .testTarget(name: "EMDesignSystemTests", dependencies: ["EMDesignSystem"]),
    ]
)
```

`Packages/EMDesignSystem/Sources/EMDesignSystem/Theme.swift`:
```swift
import SwiftUI

public enum EMTheme {
    public static let cornerRadius: CGFloat = 12
    /// Altezza minima dei bottoni "da sala": si preme di fretta, con le dita bagnate.
    public static let tapTargetMinHeight: CGFloat = 56
}
```

`Packages/EMDesignSystem/Tests/EMDesignSystemTests/SmokeTests.swift`:
```swift
import Testing
@testable import EMDesignSystem

@Test func themeLoads() {
    #expect(EMTheme.tapTargetMinHeight >= 44)
}
```

- [ ] **Step 4: Genera il progetto e verifica build + test**

Run:
```bash
cd /Users/zens/easymanager && xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager -destination 'generic/platform=iOS Simulator' build | tail -3
(cd Packages/EMCore && swift test) && (cd Packages/EMDesignSystem && swift test)
```
Expected: `BUILD SUCCEEDED`; entrambi i package: `Test run with 1 test passed`.

- [ ] **Step 5: `README.md` e commit**

`README.md`:
```markdown
# easymanager

Gestionale iOS (iPhone/iPad) per un singolo ristorante. Spec: `docs/superpowers/specs/2026-07-19-easymanager-design.md`.

## Setup
1. `brew install xcodegen supabase/tap/supabase` + Xcode 16+ + Docker
2. `xcodegen generate` → apri `EasyManager.xcodeproj`
3. `supabase start` (backend locale), credenziali: vedi `App/SupabaseConfig.swift`

## Struttura
- `App/` — target applicazione (composizione, zero logica)
- `Packages/` — Swift Package locali (EMCore, EMDesignSystem, feature…)
- `supabase/` — migrazioni, seed, config del backend
- `scripts/verify.sh` — build + tutti i test
```

```bash
git add -A && git commit -m "chore: scaffold monorepo (XcodeGen + EMCore + EMDesignSystem)

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: Backend Supabase — schema core, RLS, seed

**Files:**
- Create: `supabase/config.toml` (via `supabase init`)
- Create: `supabase/migrations/00001_core.sql`
- Create: `supabase/seed.sql`
- Create: `scripts/check_db.sh`

**Interfaces:**
- Produces: tabelle `stations`, `staff`, `menu_categories`, `menu_items`; RPC `verify_pin(p_staff_id uuid, p_pin text) → boolean` e `set_sold_out(p_item_id uuid, p_flag boolean)`; ruoli postazione in `auth.users.raw_app_meta_data->>'station_role'`.

- [ ] **Step 1: Inizializza Supabase**

Run: `cd /Users/zens/easymanager && supabase init`
Expected: creato `supabase/config.toml`.

- [ ] **Step 2: Scrivi la migrazione core**

`supabase/migrations/00001_core.sql`:
```sql
create extension if not exists pgcrypto;

-- Postazioni: ogni device è una postazione con un ruolo; il legame con Auth
-- passa da auth_user_id (un utente Supabase per postazione, creato dall'admin).
create table stations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  role text not null check (role in ('cassa','sala','cucina','admin')),
  department text,
  printer_map jsonb not null default '{}'::jsonb,
  auth_user_id uuid unique references auth.users (id),
  created_at timestamptz not null default now()
);

-- Persone: il PIN non lascia mai il server (verify_pin sotto).
create table staff (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  pin_hash text not null,
  permissions text[] not null default '{}',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table menu_categories (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  sort int not null default 0
);

create table menu_items (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references menu_categories (id),
  name text not null,
  price_cents int not null check (price_cents >= 0),
  vat_rate numeric(4,2) not null default 10.00,
  department text not null,
  variants jsonb not null default '[]'::jsonb,
  allergens text[] not null default '{}',
  sold_out boolean not null default false,
  sort int not null default 0
);

alter table stations enable row level security;
alter table staff enable row level security;
alter table menu_categories enable row level security;
alter table menu_items enable row level security;

-- Helper: ruolo della postazione loggata, letto dal JWT.
create or replace function station_role() returns text
language sql stable as $$
  select coalesce(auth.jwt() -> 'app_metadata' ->> 'station_role', '')
$$;

-- Lettura: tutte le postazioni autenticate leggono tutto (locale singolo).
create policy read_stations on stations for select to authenticated using (true);
create policy read_staff on staff for select to authenticated using (true);
create policy read_categories on menu_categories for select to authenticated using (true);
create policy read_items on menu_items for select to authenticated using (true);

-- Scrittura: solo la postazione admin (RLS grossolana per ruolo, spec §6).
create policy admin_write_stations on stations for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_staff on staff for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_categories on menu_categories for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');
create policy admin_write_items on menu_items for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- Il pin_hash non deve arrivare ai client: via il select generico,
-- concessi solo i campi pubblici.
revoke select on staff from authenticated;
grant select (id, name, permissions, active) on staff to authenticated;

-- Verifica PIN server-side.
create or replace function verify_pin(p_staff_id uuid, p_pin text)
returns boolean language sql security definer stable
set search_path = public as $$
  select exists (
    select 1 from staff
    where id = p_staff_id and active and pin_hash = crypt(p_pin, pin_hash)
  );
$$;
revoke execute on function verify_pin from anon;

-- "Esaurito" può toccarlo qualsiasi postazione (cucina in primis), i prezzi no.
create or replace function set_sold_out(p_item_id uuid, p_flag boolean)
returns void language sql security definer
set search_path = public as $$
  update menu_items set sold_out = p_flag where id = p_item_id;
$$;
revoke execute on function set_sold_out from anon;

-- Realtime sugli aggiornamenti menu (esauriti in sala, spec §5 flusso 2).
alter publication supabase_realtime add table menu_items;
```

- [ ] **Step 3: Scrivi il seed di sviluppo**

`supabase/seed.sql`:
```sql
-- Postazioni di sviluppo: un utente auth per ruolo, password 'dev-password'.
insert into auth.users (id, instance_id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
select gen_random_uuid(), '00000000-0000-0000-0000-000000000000', 'authenticated',
  'authenticated', r.email, crypt('dev-password', gen_salt('bf')), now(),
  jsonb_build_object('provider','email','providers',jsonb_build_array('email'),
                     'station_role', r.role),
  '{}'::jsonb
from (values ('cassa@dev.local','cassa'), ('sala1@dev.local','sala'),
             ('cucina@dev.local','cucina'), ('admin@dev.local','admin')) as r(email, role);

insert into stations (name, role, department, auth_user_id)
select initcap(u.raw_app_meta_data->>'station_role') || ' dev',
       u.raw_app_meta_data->>'station_role',
       case when u.raw_app_meta_data->>'station_role' = 'cucina' then 'cucina' end,
       u.id
from auth.users u where u.email like '%@dev.local';

insert into staff (name, pin_hash, permissions) values
  ('Titolare', crypt('9999', gen_salt('bf')), '{titolare,cassiere,cameriere}'),
  ('Mario',    crypt('1111', gen_salt('bf')), '{cameriere}'),
  ('Anna',     crypt('2222', gen_salt('bf')), '{cassiere,cameriere}');

insert into menu_categories (name, sort) values ('Antipasti', 0), ('Pizze', 1), ('Bar', 2);

insert into menu_items (category_id, name, price_cents, vat_rate, department, sort)
select c.id, i.name, i.price, 10.00, i.dept, i.sort
from menu_categories c
join (values
  ('Antipasti','Bruschetta', 650, 'cucina', 0),
  ('Antipasti','Tagliere',  1400, 'cucina', 1),
  ('Pizze','Margherita',     800, 'pizzeria', 0),
  ('Pizze','Diavola',       1000, 'pizzeria', 1),
  ('Bar','Caffè',            120, 'bar', 0),
  ('Bar','Spritz',           700, 'bar', 1)
) as i(cat, name, price, dept, sort) on i.cat = c.name;
```

- [ ] **Step 4: Scrivi il check dello schema**

`scripts/check_db.sh`:
```bash
#!/bin/bash
set -euo pipefail
DB_URL="postgresql://postgres:postgres@127.0.0.1:54322/postgres"
psql "$DB_URL" -tAc "select count(*) from stations"        | grep -qx "4"
psql "$DB_URL" -tAc "select count(*) from staff"           | grep -qx "3"
psql "$DB_URL" -tAc "select count(*) from menu_items"      | grep -qx "6"
psql "$DB_URL" -tAc "select verify_pin(id, '1111') from staff where name='Mario'" | grep -qx "t"
psql "$DB_URL" -tAc "select verify_pin(id, '0000') from staff where name='Mario'" | grep -qx "f"
echo "DB OK"
```

- [ ] **Step 5: Avvia, applica, verifica**

Run:
```bash
cd /Users/zens/easymanager && supabase start && supabase db reset
chmod +x scripts/check_db.sh && ./scripts/check_db.sh
```
Expected: `DB OK`. (`db reset` applica migrazione + seed da zero: è anche il test che la migrazione sia riproducibile.)

- [ ] **Step 6: Commit**

```bash
git add supabase scripts/check_db.sh .gitignore
git commit -m "feat(db): schema core (stations, staff, menu) con RLS, verify_pin, seed dev

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: EMCore — modelli e client Supabase

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Models.swift`
- Create: `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/ModelDecodingTests.swift`
- Delete: `Packages/EMCore/Sources/EMCore/EMCore.swift`, `Packages/EMCore/Tests/EMCoreTests/SmokeTests.swift`

**Interfaces:**
- Produces: `Station`, `Staff`, `MenuCategory`, `MenuItem` (`Codable`, `Sendable`, `Identifiable`); `StationRole` enum; `SupabaseConfig.makeClient()` → `SupabaseClient`; `emJSONDecoder` per i fixture di test.

- [ ] **Step 1: Scrivi il test di decodifica (fallisce: i tipi non esistono)**

`Packages/EMCore/Tests/EMCoreTests/ModelDecodingTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

@Test func decodesMenuItemFromSupabaseJSON() throws {
    let json = Data("""
    {"id":"c0a80121-7ac0-4e1c-9b6d-000000000001",
     "category_id":"c0a80121-7ac0-4e1c-9b6d-000000000002",
     "name":"Margherita","price_cents":800,"vat_rate":10.0,
     "department":"pizzeria","variants":[],"allergens":["glutine"],
     "sold_out":false,"sort":0}
    """.utf8)
    let item = try emJSONDecoder.decode(MenuItem.self, from: json)
    #expect(item.name == "Margherita")
    #expect(item.priceCents == 800)
    #expect(item.department == "pizzeria")
    #expect(item.allergens == ["glutine"])
}

@Test func decodesStation() throws {
    let json = Data("""
    {"id":"c0a80121-7ac0-4e1c-9b6d-000000000003","name":"Cassa dev",
     "role":"cassa","department":null,"printer_map":{},
     "auth_user_id":null,"created_at":"2026-07-19T10:00:00Z"}
    """.utf8)
    let s = try emJSONDecoder.decode(Station.self, from: json)
    #expect(s.role == .cassa)
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && swift test`
Expected: FAIL — `cannot find 'emJSONDecoder'` / `cannot find type 'MenuItem'`.

- [ ] **Step 3: Implementa i modelli**

`Packages/EMCore/Sources/EMCore/Models.swift`:
```swift
import Foundation

public enum StationRole: String, Codable, Sendable, CaseIterable {
    case cassa, sala, cucina, admin
}

public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let role: StationRole
    public let department: String?
    public let printerMap: [String: String]
    public let authUserId: UUID?
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, role, department
        case printerMap = "printer_map"
        case authUserId = "auth_user_id"
        case createdAt = "created_at"
    }
}

// Hashable perché la UnlockView (Task 9) lo usa come tag di un Picker.
public struct Staff: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let name: String
    public let permissions: [String]
    public let active: Bool
}

public struct MenuCategory: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let sort: Int
}

public struct MenuItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let categoryId: UUID
    public let name: String
    public let priceCents: Int
    public let vatRate: Double
    public let department: String
    public let variants: [Variant]
    public let allergens: [String]
    public let soldOut: Bool
    public let sort: Int

    public struct Variant: Codable, Sendable, Equatable {
        public let name: String
        public let priceDeltaCents: Int
        enum CodingKeys: String, CodingKey {
            case name
            case priceDeltaCents = "price_delta_cents"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, department, variants, allergens, sort
        case categoryId = "category_id"
        case priceCents = "price_cents"
        case vatRate = "vat_rate"
        case soldOut = "sold_out"
    }
}

/// Decoder allineato al formato date/JSON di PostgREST.
public let emJSONDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { decoder in
        let s = try decoder.singleValueContainer().decode(String.self)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: s) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                debugDescription: "Data non ISO8601: \(s)"))
    }
    return d
}()
```

`Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`:
```swift
import Foundation
import Supabase

public enum SupabaseConfig {
    /// Valori del Supabase locale (`supabase start`); la chiave anon locale è
    /// la demo-key fissa del CLI. In produzione si sovrascrive via variabili
    /// d'ambiente EM_SUPABASE_URL / EM_SUPABASE_ANON_KEY nello scheme.
    public static func makeClient() -> SupabaseClient {
        let env = ProcessInfo.processInfo.environment
        let url = URL(string: env["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321")!
        let key = env["EM_SUPABASE_ANON_KEY"] ?? localAnonKey
        return SupabaseClient(supabaseURL: url, supabaseKey: key)
    }

    static let localAnonKey =
        "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
}
```
Nota: se `./scripts/check_db.sh` gira ma il login del Task 7 fallisce con 401, la anon key locale è diversa: sostituire `localAnonKey` con l'output di `supabase status -o env | grep ANON_KEY`.

- [ ] **Step 4: Verifica che passi**

Run: `cd Packages/EMCore && swift test`
Expected: PASS (2 test).

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): modelli dominio, decoder e client Supabase

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: PIN — tastierino e verifica server-side

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/PinPadModel.swift`
- Create: `Packages/EMCore/Sources/EMCore/PinService.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/PinPadModelTests.swift`

**Interfaces:**
- Consumes: `SupabaseConfig.makeClient()`, `Staff` (Task 3); RPC `verify_pin` (Task 2).
- Produces: `PinPadModel` (`tap(_:)`, `deleteLast()`, `clear()`, `code: String?`); `PinService.verify(staffId:pin:) async throws -> Bool`.

- [ ] **Step 1: Test del tastierino (fallisce)**

`Packages/EMCore/Tests/EMCoreTests/PinPadModelTests.swift`:
```swift
import Testing
@testable import EMCore

// @MainActor perché PinPadModel è isolato al MainActor.
@MainActor @Test func codeIsNilUntilFourDigits() {
    let m = PinPadModel()
    m.tap(1); m.tap(2); m.tap(3)
    #expect(m.code == nil)
    m.tap(4)
    #expect(m.code == "1234")
}

@MainActor @Test func ignoresDigitsBeyondLength() {
    let m = PinPadModel()
    for d in [1, 2, 3, 4, 5] { m.tap(d) }
    #expect(m.code == "1234")
}

@MainActor @Test func deleteAndClear() {
    let m = PinPadModel()
    m.tap(9); m.tap(9)
    m.deleteLast()
    #expect(m.digits == [9])
    m.clear()
    #expect(m.digits.isEmpty)
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && swift test --filter PinPadModelTests`
Expected: FAIL — `cannot find 'PinPadModel'`.

- [ ] **Step 3: Implementa**

`Packages/EMCore/Sources/EMCore/PinPadModel.swift`:
```swift
import Observation

@Observable
@MainActor
public final class PinPadModel {
    public private(set) var digits: [Int] = []
    public let length = 4

    public init() {}

    public var code: String? {
        digits.count == length ? digits.map(String.init).joined() : nil
    }

    public func tap(_ digit: Int) {
        guard digits.count < length else { return }
        digits.append(digit)
    }

    public func deleteLast() { _ = digits.popLast() }
    public func clear() { digits.removeAll() }
}
```

`Packages/EMCore/Sources/EMCore/PinService.swift`:
```swift
import Foundation
import Supabase

public struct PinService: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// Il PIN viaggia solo verso la RPC; l'hash non lascia mai il server.
    public func verify(staffId: UUID, pin: String) async throws -> Bool {
        struct Params: Encodable { let p_staff_id: UUID; let p_pin: String }
        return try await client
            .rpc("verify_pin", params: Params(p_staff_id: staffId, p_pin: pin))
            .execute().value
    }
}
```

- [ ] **Step 4: Verifica che passi**

Run: `cd Packages/EMCore && swift test --filter PinPadModelTests`
Expected: PASS (3 test).

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): tastierino PIN e verifica via RPC

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: Coda offline delle scritture

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/PendingWriteQueue.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/PendingWriteQueueTests.swift`

**Interfaces:**
- Produces: `PendingWrite` (Codable, `id`, `kind: String`, `payload: Data`, `createdAt`); `WriteSender` protocol (`send(_ write: PendingWrite) async throws`); `PendingWriteQueue` actor (`enqueue(_:)`, `flush()`, `pendingCount`, persistenza su file). I repository dei piani successivi vi accodano le insert quando la rete manca (spec §3).

- [ ] **Step 1: Test (fallisce)**

`Packages/EMCore/Tests/EMCoreTests/PendingWriteQueueTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

/// Sender finto: fallisce finché `failing` è true, registra i successi.
actor FakeSender: WriteSender {
    var failing: Bool
    var sent: [PendingWrite] = []
    init(failing: Bool) { self.failing = failing }
    func setFailing(_ f: Bool) { failing = f }
    func send(_ write: PendingWrite) async throws {
        if failing { throw URLError(.notConnectedToInternet) }
        sent.append(write)
    }
}

func tempFile() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("queue-\(UUID().uuidString).json")
}

func makeWrite(_ kind: String) -> PendingWrite {
    PendingWrite(id: UUID(), kind: kind, payload: Data("{}".utf8), createdAt: .now)
}

@Test func keepsWritesWhileOfflineThenDrainsInOrder() async throws {
    let sender = FakeSender(failing: true)
    let q = PendingWriteQueue(sender: sender, fileURL: tempFile())
    await q.enqueue(makeWrite("a"))
    await q.enqueue(makeWrite("b"))
    await q.flush()
    #expect(await q.pendingCount == 2)

    await sender.setFailing(false)
    await q.flush()
    #expect(await q.pendingCount == 0)
    #expect(await sender.sent.map(\.kind) == ["a", "b"])
}

@Test func persistsAcrossInstances() async throws {
    let file = tempFile()
    let q1 = PendingWriteQueue(sender: FakeSender(failing: true), fileURL: file)
    await q1.enqueue(makeWrite("sopravvive"))

    let sender = FakeSender(failing: false)
    let q2 = PendingWriteQueue(sender: sender, fileURL: file)
    await q2.flush()
    #expect(await sender.sent.map(\.kind) == ["sopravvive"])
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && swift test --filter PendingWriteQueueTests`
Expected: FAIL — `cannot find type 'WriteSender'`.

- [ ] **Step 3: Implementa**

`Packages/EMCore/Sources/EMCore/PendingWriteQueue.swift`:
```swift
import Foundation

public struct PendingWrite: Codable, Sendable, Equatable {
    public let id: UUID
    /// Etichetta dell'operazione (es. "order.insert"): il sender la usa per
    /// instradare il payload alla tabella/RPC giusta.
    public let kind: String
    public let payload: Data
    public let createdAt: Date

    public init(id: UUID, kind: String, payload: Data, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.payload = payload
        self.createdAt = createdAt
    }
}

public protocol WriteSender: Sendable {
    func send(_ write: PendingWrite) async throws
}

/// Coda FIFO su disco: enqueue → persist → flush. Al primo errore il flush si
/// ferma e riprova alla chiamata successiva (spec §3: niente merge, coda e basta).
public actor PendingWriteQueue {
    private var queue: [PendingWrite]
    private let fileURL: URL
    private let sender: WriteSender

    public init(sender: WriteSender, fileURL: URL) {
        self.sender = sender
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([PendingWrite].self, from: data) {
            queue = saved
        } else {
            queue = []
        }
    }

    public var pendingCount: Int { queue.count }

    public func enqueue(_ write: PendingWrite) {
        queue.append(write)
        persist()
    }

    public func flush() async {
        while let next = queue.first {
            do {
                try await sender.send(next)
                queue.removeFirst()
                persist()
            } catch {
                break // offline o server giù: si riproverà
            }
        }
    }

    private func persist() {
        try? JSONEncoder().encode(queue).write(to: fileURL, options: .atomic)
    }
}
```

- [ ] **Step 4: Verifica che passi**

Run: `cd Packages/EMCore && swift test --filter PendingWriteQueueTests`
Expected: PASS (2 test).

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): coda offline FIFO persistente per le scritture

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: Realtime — osservatore dei cambi tabella

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/RealtimeObserver.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/RealtimeIntegrationTests.swift`

**Interfaces:**
- Consumes: `SupabaseConfig.makeClient()` (Task 3).
- Produces: `RealtimeObserver.changes(table:) -> AsyncStream<TableChange>` con `TableChange` enum (`insert(JSONObject)`, `update(JSONObject)`, `delete`). I piani 3-4 lo usano per comande e stati (spec §3: comanda in cucina < 1 s).

- [ ] **Step 1: Scrivi il test di integrazione (fallisce a compilare)**

I test di integrazione girano solo con Supabase locale attivo: sono marcati `.enabled(if:)` sulla variabile `EM_IT` così `swift test` resta verde anche senza Docker.

`Packages/EMCore/Tests/EMCoreTests/RealtimeIntegrationTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

let integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: integrationEnabled))
struct RealtimeIntegrationTests {
    @Test func receivesMenuItemUpdate() async throws {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cucina@dev.local", password: "dev-password")

        let items: [MenuItem] = try await client.from("menu_items")
            .select().eq("name", value: "Caffè").execute().value
        let caffe = try #require(items.first)

        let observer = RealtimeObserver(client: client)
        let stream = await observer.changes(table: "menu_items")

        // Genera un update dopo l'iscrizione.
        Task {
            try? await Task.sleep(for: .seconds(1))
            struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
            _ = try? await client.rpc("set_sold_out",
                params: P(p_item_id: caffe.id, p_flag: !caffe.soldOut)).execute()
        }

        var received = false
        for await change in stream {
            if case .update = change { received = true; break }
        }
        #expect(received)
        await observer.stop()
    }
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && swift test --filter RealtimeIntegrationTests`
Expected: FAIL a compilazione — `cannot find 'RealtimeObserver'`.

- [ ] **Step 3: Implementa**

`Packages/EMCore/Sources/EMCore/RealtimeObserver.swift`:
```swift
import Foundation
import Supabase

public enum TableChange: Sendable {
    case insert(JSONObject)
    case update(JSONObject)
    case delete
}

/// Wrapper minimo su Realtime v2: una subscription per tabella, eventi come
/// AsyncStream. Chi consuma decodifica il JSONObject nel proprio modello.
public actor RealtimeObserver {
    private let client: SupabaseClient
    private var channel: RealtimeChannelV2?

    public init(client: SupabaseClient) { self.client = client }

    public func changes(table: String) -> AsyncStream<TableChange> {
        let channel = client.channel("public:\(table)")
        self.channel = channel
        let (stream, continuation) = AsyncStream.makeStream(of: TableChange.self)

        let changes = channel.postgresChange(AnyAction.self, schema: "public", table: table)
        Task {
            await channel.subscribe()
            for await action in changes {
                switch action {
                case .insert(let a): continuation.yield(.insert(a.record))
                case .update(let a): continuation.yield(.update(a.record))
                case .delete: continuation.yield(.delete)
                }
            }
            continuation.finish()
        }
        return stream
    }

    public func stop() async {
        if let channel { await client.removeChannel(channel) }
        channel = nil
    }
}
```
Nota per l'esecutore: i nomi API di supabase-swift 2.x (`channel`, `postgresChange`, `AnyAction`, `record`) vanno verificati contro la versione risolta in `Package.resolved`; se differiscono, adeguare il wrapper mantenendo **invariata** l'interfaccia pubblica (`changes(table:)`, `TableChange`, `stop()`), che è ciò su cui contano i piani successivi.

- [ ] **Step 4: Verifica (unit senza Docker, integrazione con Docker)**

Run:
```bash
cd Packages/EMCore && swift test          # la suite integrazione risulta skipped
supabase start && supabase db reset       # dalla root del repo
EM_IT=1 swift test --filter RealtimeIntegrationTests
```
Expected: prima esecuzione verde con suite skipped; seconda: PASS (1 test, entro ~10 s).

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): RealtimeObserver con test di integrazione su Supabase locale

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 7: Repository — menù e staff

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/MenuRepository.swift`
- Create: `Packages/EMCore/Sources/EMCore/StaffRepository.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/RepositoryIntegrationTests.swift`

**Interfaces:**
- Consumes: modelli e client (Task 3), RPC `set_sold_out` (Task 2), pattern `.enabled(if: integrationEnabled)` (Task 6).
- Produces: `MenuRepository` (`categories()`, `items()`, `setSoldOut(itemId:_:)`); `StaffRepository` (`activeStaff()`); `StationRepository` (`myStation()` — la riga `stations` dell'utente loggato). Sono le API dati per i piani 2-8.

- [ ] **Step 1: Test di integrazione (fallisce a compilare)**

`Packages/EMCore/Tests/EMCoreTests/RepositoryIntegrationTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled))
struct RepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsSeededMenu() async throws {
        let repo = MenuRepository(client: try await loggedClient())
        let cats = try await repo.categories()
        #expect(cats.map(\.name) == ["Antipasti", "Pizze", "Bar"])
        let items = try await repo.items()
        #expect(items.count == 6)
        #expect(items.contains { $0.name == "Margherita" && $0.priceCents == 800 })
    }

    @Test func togglesSoldOutViaRPC() async throws {
        let repo = MenuRepository(client: try await loggedClient())
        let spritz = try #require(try await repo.items().first { $0.name == "Spritz" })
        try await repo.setSoldOut(itemId: spritz.id, true)
        #expect(try await repo.items().first { $0.id == spritz.id }?.soldOut == true)
        try await repo.setSoldOut(itemId: spritz.id, false)
    }

    @Test func staffListHasNoPinAndOnlyActive() async throws {
        let repo = StaffRepository(client: try await loggedClient())
        let staff = try await repo.activeStaff()
        #expect(staff.count == 3)
        #expect(staff.contains { $0.name == "Mario" })
    }

    @Test func myStationMatchesLogin() async throws {
        let repo = StationRepository(client: try await loggedClient())
        let station = try await repo.myStation()
        #expect(station.role == .cassa)
    }
}
```

- [ ] **Step 2: Verifica che fallisca**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter RepositoryIntegrationTests`
Expected: FAIL a compilazione — `cannot find 'MenuRepository'`.

- [ ] **Step 3: Implementa**

`Packages/EMCore/Sources/EMCore/MenuRepository.swift`:
```swift
import Foundation
import Supabase

public struct MenuRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func categories() async throws -> [MenuCategory] {
        try await client.from("menu_categories").select()
            .order("sort").execute().value
    }

    public func items() async throws -> [MenuItem] {
        try await client.from("menu_items").select()
            .order("sort").execute().value
    }

    public func setSoldOut(itemId: UUID, _ flag: Bool) async throws {
        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: itemId, p_flag: flag)).execute()
    }
}
```

`Packages/EMCore/Sources/EMCore/StaffRepository.swift`:
```swift
import Foundation
import Supabase

public struct StaffRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func activeStaff() async throws -> [Staff] {
        try await client.from("staff")
            .select("id, name, permissions, active")
            .eq("active", value: true)
            .order("name").execute().value
    }
}

public struct StationRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public struct NoStationForUser: Error {}

    /// La riga stations legata all'utente auth della sessione corrente.
    public func myStation() async throws -> Station {
        let userId = try await client.auth.session.user.id
        let rows: [Station] = try await client.from("stations")
            .select().eq("auth_user_id", value: userId).execute().value
        guard let station = rows.first else { throw NoStationForUser() }
        return station
    }
}
```

- [ ] **Step 4: Verifica che passi**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter RepositoryIntegrationTests`
Expected: PASS (4 test). (Richiede `supabase db reset` fresco se il DB è sporco.)

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore
git commit -m "feat(core): repository menù, staff e postazione con test di integrazione

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 8: EMDesignSystem — tastierino PIN e bottoni da sala

**Files:**
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/EMButton.swift`
- Create: `Packages/EMDesignSystem/Sources/EMDesignSystem/PinPadView.swift`

**Interfaces:**
- Consumes: `EMTheme` (Task 1). Il modello del PIN resta in EMCore; la view riceve callback puri (nessuna dipendenza EMDesignSystem→EMCore, spec §4).
- Produces: `EMButton(title:role:action:)` stile grande da sala; `PinPadView(digitsCount:onDigit:onDelete:)`.

- [ ] **Step 1: Implementa le view (niente TDD: solo layout, zero logica)**

`Packages/EMDesignSystem/Sources/EMDesignSystem/EMButton.swift`:
```swift
import SwiftUI

/// Bottone "da sala": grande, alto contrasto, si preme senza guardare.
public struct EMButton: View {
    let title: String
    let role: ButtonRole?
    let action: () -> Void

    public init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }

    public var body: some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: EMTheme.tapTargetMinHeight)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: EMTheme.cornerRadius))
    }
}

#Preview {
    VStack {
        EMButton("Invia comanda") {}
        EMButton("Annulla", role: .destructive) {}
    }.padding()
}
```

`Packages/EMDesignSystem/Sources/EMDesignSystem/PinPadView.swift`:
```swift
import SwiftUI

/// Tastierino numerico: la logica (limite cifre, codice) vive nel chiamante.
public struct PinPadView: View {
    let digitsCount: Int
    let onDigit: (Int) -> Void
    let onDelete: () -> Void

    public init(digitsCount: Int, onDigit: @escaping (Int) -> Void,
                onDelete: @escaping () -> Void) {
        self.digitsCount = digitsCount
        self.onDigit = onDigit
        self.onDelete = onDelete
    }

    public var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < digitsCount ? Color.primary : Color.secondary.opacity(0.25))
                        .frame(width: 14, height: 14)
                }
            }
            let rows: [[Int?]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [nil, 0, -1]]
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            switch rows[r][c] {
                            case .some(-1):
                                key("⌫", action: onDelete)
                            case .some(let d):
                                key("\(d)") { onDigit(d) }
                            case nil:
                                Color.clear.frame(width: 72, height: 72)
                            }
                        }
                    }
                }
            }
        }
    }

    private func key(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.title)
                .frame(width: 72, height: 72)
                .background(Circle().fill(Color.secondary.opacity(0.15)))
        }.buttonStyle(.plain)
    }
}

#Preview { PinPadView(digitsCount: 2, onDigit: { _ in }, onDelete: {}) }
```

- [ ] **Step 2: Verifica che compili**

Run: `cd Packages/EMDesignSystem && swift build && swift test`
Expected: build ok, 1 smoke test PASS.

- [ ] **Step 3: Commit**

```bash
git add Packages/EMDesignSystem
git commit -m "feat(design): EMButton e PinPadView

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 9: App shell — setup postazione, sblocco PIN, faccia per ruolo

**Files:**
- Create: `App/AppModel.swift`, `App/StationSetupView.swift`, `App/UnlockView.swift`
- Modify: `App/RootView.swift`

**Interfaces:**
- Consumes: `SupabaseConfig`, `StationRepository`, `StaffRepository`, `PinService`, `PinPadModel` (EMCore); `EMButton`, `PinPadView` (EMDesignSystem).
- Produces: `AppModel` (`@Observable`, stati `needsSetup / locked / ready`); flusso: login postazione → sblocco PIN → placeholder del ruolo. I piani 2-8 sostituiscono i placeholder con i moduli veri.

- [ ] **Step 1: Implementa `AppModel`**

`App/AppModel.swift`:
```swift
import Foundation
import Observation
import EMCore
import Supabase

@Observable
@MainActor
final class AppModel {
    enum Phase: Equatable {
        case loading
        case needsSetup          // nessuna sessione: configurare la postazione
        case locked(Station)     // postazione nota, serve il PIN di una persona
        case ready(Station, Staff)
    }

    private(set) var phase: Phase = .loading
    var lastError: String?

    let client: SupabaseClient

    init(client: SupabaseClient = SupabaseConfig.makeClient()) {
        self.client = client
    }

    func start() async {
        do {
            _ = try await client.auth.session   // sessione persistita dal SDK
            let station = try await StationRepository(client: client).myStation()
            phase = .locked(station)
        } catch {
            phase = .needsSetup
        }
    }

    func configure(email: String, password: String) async {
        do {
            _ = try await client.auth.signIn(email: email, password: password)
            let station = try await StationRepository(client: client).myStation()
            lastError = nil
            phase = .locked(station)
        } catch {
            lastError = "Accesso postazione fallito: \(error.localizedDescription)"
        }
    }

    func unlock(staff: Staff, pin: String) async {
        guard case .locked(let station) = phase else { return }
        do {
            if try await PinService(client: client).verify(staffId: staff.id, pin: pin) {
                lastError = nil
                phase = .ready(station, staff)
            } else {
                lastError = "PIN errato"
            }
        } catch {
            lastError = "Verifica PIN fallita: \(error.localizedDescription)"
        }
    }

    func lock() {
        if case .ready(let station, _) = phase { phase = .locked(station) }
    }
}
```

- [ ] **Step 2: Implementa le view**

`App/StationSetupView.swift`:
```swift
import SwiftUI
import EMDesignSystem

struct StationSetupView: View {
    let model: AppModel
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        Form {
            Section("Configura postazione") {
                TextField("Email postazione", text: $email)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                SecureField("Password", text: $password)
            }
            if let err = model.lastError {
                Text(err).foregroundStyle(.red)
            }
            EMButton("Collega postazione") {
                Task { await model.configure(email: email, password: password) }
            }
        }
    }
}
```

`App/UnlockView.swift`:
```swift
import SwiftUI
import EMCore
import EMDesignSystem

struct UnlockView: View {
    let model: AppModel
    let station: Station
    @State private var staffList: [Staff] = []
    @State private var selected: Staff?
    @State private var pinPad = PinPadModel()

    var body: some View {
        VStack(spacing: 24) {
            Text(station.name).font(.largeTitle.bold())
            Picker("Chi sei?", selection: $selected) {
                Text("—").tag(Staff?.none)
                ForEach(staffList) { s in Text(s.name).tag(Staff?.some(s)) }
            }.pickerStyle(.segmented)

            PinPadView(digitsCount: pinPad.digits.count,
                       onDigit: { pinPad.tap($0) },
                       onDelete: { pinPad.deleteLast() })

            if let err = model.lastError { Text(err).foregroundStyle(.red) }
        }
        .padding()
        .task {
            staffList = (try? await StaffRepository(client: model.client).activeStaff()) ?? []
        }
        .onChange(of: pinPad.code) { _, code in
            guard let code, let staff = selected else { return }
            Task {
                await model.unlock(staff: staff, pin: code)
                pinPad.clear()
            }
        }
    }
}
```

`App/RootView.swift` (sostituisce il placeholder del Task 1):
```swift
import SwiftUI
import EMCore

struct RootView: View {
    @State private var model = AppModel()

    var body: some View {
        Group {
            switch model.phase {
            case .loading:
                ProgressView()
            case .needsSetup:
                StationSetupView(model: model)
            case .locked(let station):
                UnlockView(model: model, station: station)
            case .ready(let station, let staff):
                roleHome(station: station, staff: staff)
            }
        }
        .task { await model.start() }
    }

    /// Placeholder per ruolo: i piani 2-8 li sostituiscono coi moduli veri.
    @ViewBuilder
    private func roleHome(station: Station, staff: Staff) -> some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("Postazione \(station.role.rawValue.capitalized)")
                    .font(.largeTitle.bold())
                Text("Operatore: \(staff.name)")
            }
            .toolbar {
                Button("Blocca") { model.lock() }
            }
        }
    }
}
```

- [ ] **Step 3: Build + verifica manuale in simulatore**

Run:
```bash
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' build | tail -3
```
Expected: `BUILD SUCCEEDED`.

Verifica manuale (con `supabase start` attivo): lanciare l'app in simulatore, collegare la postazione con `cassa@dev.local` / `dev-password`, scegliere "Mario", digitare PIN `1111` → schermata "Postazione Cassa, Operatore: Mario"; PIN `0000` → "PIN errato"; "Blocca" torna al tastierino.

- [ ] **Step 4: Commit**

```bash
git add App project.yml
git commit -m "feat(app): shell postazione — setup, sblocco PIN, faccia per ruolo

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 10: Script di verifica unico

**Files:**
- Create: `scripts/verify.sh`

**Interfaces:**
- Produces: `./scripts/verify.sh` — il comando unico di fine-lavoro per questo e per i piani futuri (ogni piano vi aggiunge i propri package).

- [ ] **Step 1: Scrivi lo script**

`scripts/verify.sh`:
```bash
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Package tests =="
for pkg in Packages/*/; do
  echo "-- $pkg"
  (cd "$pkg" && swift test)
done

echo "== App build =="
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3

if [ "${EM_IT:-0}" = "1" ]; then
  echo "== DB check =="
  ./scripts/check_db.sh
  echo "== Integration tests =="
  (cd Packages/EMCore && EM_IT=1 swift test)
fi
echo "VERIFY OK"
```

- [ ] **Step 2: Esegui entrambe le modalità**

Run:
```bash
chmod +x scripts/verify.sh
./scripts/verify.sh                          # senza backend
supabase db reset && EM_IT=1 ./scripts/verify.sh   # con backend locale
```
Expected: due volte `VERIFY OK`.

- [ ] **Step 3: Commit finale**

```bash
git add scripts/verify.sh
git commit -m "chore: script di verifica unico (test package + build app + integrazione)

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```
