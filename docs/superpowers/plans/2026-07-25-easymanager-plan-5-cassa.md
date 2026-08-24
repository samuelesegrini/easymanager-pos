# Cassa / Checkout (Piano 5) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `Checkout` package — the cash-desk flow that turns an open order into money: split (whole / per-consumazione / alla romana / per importo), multiple + mixed payment methods, permission-gated discounts, a fiscal receipt via `FiscalRegister`, and freeing the table when settled.

**Architecture:** Reads the open order + lines from `EMCore` (Piano 3) and settles it against the `EMHardwareKit` protocols (Piano 2): each electronic part goes to a `PaymentTerminal` when one is configured (otherwise the operator types the outcome — "POS manuale"), and at settle the whole order becomes one `FiscalReceipt` battuto on the `FiscalRegister`. Payments live in a new `payments` table; a `record_payment` RPC records each part and auto-closes the order (frees the table) when paid ≥ total, so the "is it paid?" truth stays in the database. The split/rounding/fiscal-mapping logic is pure and exhaustively unit-tested; the orchestration is integration-tested with fake hardware.

**Tech Stack:** Swift 6 / SwiftUI, Swift Testing, supabase-swift (PostgREST), local Supabase for DB checks via `docker exec`, `EMHardwareKit` (`Money`, `FiscalReceipt`, `FiscalRegister`, `PaymentTerminal`).

## Global Constraints

- **Money is always `EMHardwareKit.Money`** (integer cents, `Comparable`, `+`/`-`, `.zero`, `.formatted()`) — never floating point. Splits must sum **exactly** to the total (distribute remainder cents, don't drop them). (Money.swift, spec §7)
- **Packages target `[.iOS("27.0"), .macOS("27.0")]`** to match the monorepo (e.g. `Packages/OrderTaking/Package.swift`); `.macOS` lets `swift test` run on the host. The app itself is iOS 27. Swift 6 strict concurrency. `Checkout` depends only on `EMCore`, `EMHardwareKit`, `EMDesignSystem`; feature packages never import each other. (spec §4)
- **Domain language is Italian** — types, copy, commit messages (`conto`, `scontrino`, `resto`, `alla romana`).
- **Tests are Swift Testing.** Integration suites gate on `EM_IT`: `@Suite(.enabled(if: integrationEnabled), .serialized)` with `integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"`; login `cassa1@dev.local` / `dev-password` (a `cassa`-role station — see Task 1 seed note). Seed tables `1`–`4`,`D1`,`D2`; menu `Margherita` (dept `pizzeria`, a VAT rate); staff `Mario`.
- **DB checks are bash harnesses** through `docker exec -i "$CONTAINER" psql`, wrapped in `begin; … rollback;`, asserting under `set_config('request.jwt.claims', …)` + `set local role authenticated`. `psql` is not on the host. `supabase migration up` applies a new migration without a reset.
- **Never fail silently on money** (spec §10): a declined/timed-out POS → retry / change method / manual with reason; a fiscal error (`HardwareError`, has `.displayMessage`) → surface it with a retry, never swallow. Never close an order that isn't fully covered.

---

### Task 1: Schema — `payments`, VAT snapshot, `record_payment` RPC

**Files:**
- Create: `supabase/migrations/00007_payments.sql`
- Create: `scripts/check_payments_db.sh`
- Modify: `scripts/verify.sh` (EM_IT block)
- Modify: `supabase/seed.sql` (add a `cassa` station login if absent — see Step 1 note)

**Interfaces:**
- Consumes: `orders`, `order_lines`, `menu_items` (`vat_rate`), `staff`, `station_role()`.
- Produces:
  - `order_lines.vat_rate numeric not null` — snapshotted at insert like price/department, immutable after.
  - table `public.payments(id, order_id, method('contanti'|'pos'|'altro'), amount_cents>0, pos_reference, fiscal_document, customer_id, staff_id, created_at)`, RLS on, `select` to authenticated, no direct insert.
  - `record_payment(p_order_id uuid, p_method text, p_amount_cents int, p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid) returns uuid` — security definer; role `cassa`/`admin`; inserts the payment and closes the order (`status='chiuso'`, `closed_at=now()`) once `sum(payments) >= sum(order_lines total)`.
  - `stamp_fiscal_document(p_order_id uuid, p_document text) returns void` — writes `fiscal_document` onto the order's latest payment (used by `settle()` after the RT assigns a number).

- [ ] **Step 1: Write the failing harness**

> Seed note: the integration login `cassa1@dev.local` must exist as a `cassa`-role station. If `supabase/seed.sql` has no cassa station, add one mirroring the existing `sala1` station row (same shape, `role='cassa'`). Confirm with `docker exec -i supabase_db_easymanager psql -U postgres -d postgres -tAc "select name,role from stations"` after `supabase db reset`.

Create `scripts/check_payments_db.sh`:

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
    echo "FAIL: $label -- atteso '$expected', ottenuto '$actual'" >&2; exit 1
  fi
}
assert_sql_succeeds() {
  local label="$1" sql="$2"
  if ! db_query "$sql" >/dev/null; then echo "FAIL: $label" >&2; exit 1; fi
}

assert f "authenticated non inserisce pagamenti direttamente" \
  "select has_table_privilege('authenticated','payments','insert')"
assert t "record_payment usa security definer" \
  "select prosecdef from pg_proc where oid='public.record_payment(uuid,text,int,text,text,uuid,uuid)'::regprocedure"
assert t "order_lines congela vat_rate" \
  "select has_column_privilege('authenticated','order_lines','vat_rate','select')"

assert_sql_succeeds "record_payment somma, chiude a saldo, e la cucina non incassa" "
begin;
select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cassa\"}}', true);
set local role authenticated;
do \$\$
declare
  v_table uuid; v_staff uuid; v_item uuid; v_order uuid; v_total bigint; v_sub uuid := gen_random_uuid();
begin
  select id into v_table from tables where name='1';
  select id into v_staff from staff where name='Mario';
  select id into v_item from menu_items where name='Margherita';
  perform submit_order(v_sub, v_table, 2, v_staff,
    jsonb_build_array(jsonb_build_object('menu_item_id',v_item,'quantity',2,'variants','[]'::jsonb,'course',1)));
  select order_id into v_order from order_submissions where id=v_sub;
  select sum(unit_price_cents*quantity) into v_total from order_lines where order_id=v_order;
  if (select vat_rate from order_lines where order_id=v_order limit 1) is null then
    raise exception 'vat_rate non congelato'; end if;

  -- pagamento parziale: l'ordine resta aperto
  perform record_payment(v_order,'contanti', (v_total/2)::int, null, null, v_staff, null);
  if (select status from orders where id=v_order) <> 'aperto' then
    raise exception 'ordine chiuso prima del saldo'; end if;

  -- saldo: l'ordine si chiude (tavolo libero)
  perform record_payment(v_order,'pos', (v_total - v_total/2)::int, 'TXN-1', null, v_staff, null);
  if (select status from orders where id=v_order) <> 'chiuso' then
    raise exception 'ordine non chiuso a saldo'; end if;
  if (select count(*) from payments where order_id=v_order) <> 2 then
    raise exception 'pagamenti non registrati'; end if;

  -- timbro fiscale sull'ultimo pagamento
  perform stamp_fiscal_document(v_order, 'DOC-9');
  if (select fiscal_document from payments where order_id=v_order order by created_at desc limit 1) <> 'DOC-9' then
    raise exception 'documento fiscale non timbrato'; end if;
end
\$\$;

select set_config('request.jwt.claims','{\"app_metadata\":{\"station_role\":\"cucina\"}}', true);
do \$\$
declare v_order uuid;
begin
  select id into v_order from orders where status='aperto' limit 1;
  begin
    perform record_payment(coalesce(v_order, gen_random_uuid()),'contanti',100,null,null,null,null);
    raise exception 'cucina ha incassato';
  exception when insufficient_privilege then null;
  end;
end
\$\$;
rollback;"

echo "PAYMENTS DB OK"
```

Then: `chmod +x scripts/check_payments_db.sh`

- [ ] **Step 2: Run it to verify it fails**

Run: `./scripts/check_payments_db.sh`
Expected: FAIL — `payments`/`record_payment`/`vat_rate` don't exist.

- [ ] **Step 3: Write the migration**

Create `supabase/migrations/00007_payments.sql`:

```sql
-- L'aliquota IVA va congelata sulla riga al momento dell'ordine, come già
-- prezzo/reparto/nome: lo scontrino fiscale la usa e non deve cambiare se il
-- listino cambia dopo. Le righe già esistenti restano a 0 (default): nessun
-- ordine storico è in gioco in questo piano.
alter table order_lines add column vat_rate numeric not null default 0;

-- Rigenera il trigger di snapshot per copiare anche vat_rate dal menu.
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
  perform 1 from orders where id = new.order_id and status = 'aperto' for share;
  if not found then raise exception 'la comanda non e aperta' using errcode = '23514'; end if;
  select * into menu_row from menu_items where id = new.menu_item_id;
  if not found then raise exception 'piatto inesistente' using errcode = '23503'; end if;
  if menu_row.sold_out then raise exception 'piatto esaurito' using errcode = '23514'; end if;
  if jsonb_typeof(new.variants) <> 'array' then
    raise exception 'variants deve essere un array' using errcode = '23514'; end if;
  if exists (select 1 from jsonb_array_elements(new.variants) value
             group by value having count(*) > 1) then
    raise exception 'variante duplicata' using errcode = '23514'; end if;
  for selected in select value from jsonb_array_elements(new.variants) loop
    if jsonb_typeof(selected) <> 'object' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    if (select array_agg(key order by key) from jsonb_object_keys(selected) key)
        is distinct from array['name', 'price_delta_cents'] then
      raise exception 'chiavi variante non valide' using errcode = '23514'; end if;
    if jsonb_typeof(selected->'price_delta_cents') <> 'number'
       or coalesce(selected->>'name', '') = '' then
      raise exception 'variante malformata' using errcode = '23514'; end if;
    select (allowed->>'price_delta_cents')::int into matched_delta
      from jsonb_array_elements(menu_row.variants) allowed
      where allowed->>'name' = selected->>'name'
        and (allowed->>'price_delta_cents')::int = (selected->>'price_delta_cents')::int
      limit 1;
    if not found then raise exception 'variante non presente nel menu' using errcode = '23514'; end if;
    delta_total := delta_total + matched_delta;
  end loop;
  final_price := menu_row.price_cents::bigint + delta_total;
  if final_price < 0 or final_price > 2147483647 then
    raise exception 'prezzo finale fuori intervallo' using errcode = '22003'; end if;
  new.item_name := menu_row.name;
  new.unit_price_cents := final_price::int;
  new.department := menu_row.department;
  new.vat_rate := menu_row.vat_rate;
  return new;
end;
$$;

-- Estende il guardiano di immutabilità dello snapshot al nuovo campo.
create or replace function prevent_order_line_snapshot_change()
returns trigger language plpgsql security invoker
set search_path = public, pg_temp as $$
begin
  if old.item_name is distinct from new.item_name
     or old.unit_price_cents is distinct from new.unit_price_cents
     or old.department is distinct from new.department
     or old.vat_rate is distinct from new.vat_rate then
    raise exception 'i campi snapshot non sono modificabili' using errcode = '23514';
  end if;
  return new;
end;
$$;

-- N pagamenti per ordine (split e misti). Metodo secondo lo schema §5.
create table payments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references orders (id) on delete cascade,
  method text not null check (method in ('contanti','pos','altro')),
  amount_cents int not null check (amount_cents > 0),
  pos_reference text,
  fiscal_document text,
  customer_id uuid,               -- loyalty (Piano 7); nullo per ora
  staff_id uuid references staff (id),
  created_at timestamptz not null default now()
);
create index payments_by_order on payments (order_id);

alter table payments enable row level security;
grant select on payments to authenticated;
revoke insert, update, delete on payments from anon, authenticated;
revoke truncate, trigger, references on payments from anon, authenticated;
create policy read_payments on payments for select to authenticated using (true);

-- Registra un pagamento e chiude l'ordine quando è saldato. Security definer:
-- la scrittura passa solo di qui, mai un insert diretto (come orders/order_lines).
create or replace function record_payment(
  p_order_id uuid, p_method text, p_amount_cents int,
  p_pos_reference text, p_fiscal_document text, p_staff_id uuid, p_customer_id uuid
) returns uuid language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  v_payment uuid;
  v_total bigint;
  v_paid bigint;
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato a incassare' using errcode = '42501';
  end if;
  if p_amount_cents is null or p_amount_cents <= 0 then
    raise exception 'importo non valido' using errcode = '23514';
  end if;
  -- Blocca l'ordine: serializza incassi concorrenti sullo stesso conto.
  perform 1 from orders where id = p_order_id and status = 'aperto' for update;
  if not found then
    raise exception 'ordine non aperto' using errcode = '23514';
  end if;

  insert into payments (order_id, method, amount_cents, pos_reference,
                        fiscal_document, staff_id, customer_id)
    values (p_order_id, p_method, p_amount_cents, p_pos_reference,
            p_fiscal_document, p_staff_id, p_customer_id)
    returning id into v_payment;

  select coalesce(sum(unit_price_cents::bigint * quantity), 0) into v_total
    from order_lines where order_id = p_order_id;
  select coalesce(sum(amount_cents::bigint), 0) into v_paid
    from payments where order_id = p_order_id;

  if v_paid >= v_total then
    update orders set status = 'chiuso', closed_at = now() where id = p_order_id;
  end if;
  return v_payment;
end;
$$;
revoke execute on function record_payment(uuid,text,int,text,text,uuid,uuid) from public, anon;
grant execute on function record_payment(uuid,text,int,text,text,uuid,uuid) to authenticated;

-- Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine,
-- dopo che la RT lo ha assegnato (l'ordine può già essere chiuso).
create or replace function stamp_fiscal_document(p_order_id uuid, p_document text)
returns void language plpgsql security definer
set search_path = public, pg_temp as $$
begin
  if station_role() not in ('cassa','admin') then
    raise exception 'ruolo non autorizzato' using errcode = '42501';
  end if;
  update payments set fiscal_document = p_document
   where id = (select id from payments where order_id = p_order_id
               order by created_at desc limit 1);
end;
$$;
revoke execute on function stamp_fiscal_document(uuid,text) from public, anon;
grant execute on function stamp_fiscal_document(uuid,text) to authenticated;
```

- [ ] **Step 4: Apply and run the harness**

Run: `supabase migration up && ./scripts/check_payments_db.sh`
Expected: `PAYMENTS DB OK`.

- [ ] **Step 5: Wire into verify.sh**

In `scripts/verify.sh`, in the `EM_IT` block after the kitchen harness:

```bash
  echo "== Kitchen DB harness =="
  ./scripts/check_kitchen_db.sh
  echo "== Payments DB harness =="
  ./scripts/check_payments_db.sh
```

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/00007_payments.sql scripts/check_payments_db.sh scripts/verify.sh supabase/seed.sql
git commit -m "feat(db): tabella payments + snapshot IVA + RPC record_payment/stamp_fiscal_document"
```

---

### Task 2: EMCore — `Payment` model + `CheckoutRepository`

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/OrderModels.swift` (add `Payment`, `CheckoutPaymentMethod`, and `vatRate` on `OrderLine`)
- Create: `Packages/EMCore/Sources/EMCore/CheckoutRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/CheckoutRepositoryIntegrationTests.swift`

**Interfaces:**
- Consumes: `OrderRepository` (`submitOrder`, `lines`), `record_payment`/`stamp_fiscal_document` RPCs, `payments` table.
- Produces:
  - `OrderLine.vatRate: Double` (decodes `vat_rate`).
  - `enum CheckoutPaymentMethod: String, Codable { case contanti, pos, altro }`.
  - `struct Payment: Codable, Sendable, Identifiable { id, orderId, method: CheckoutPaymentMethod, amountCents, posReference?, fiscalDocument?, customerId?, staffId?, createdAt }`.
  - `struct CheckoutRepository { init(client:); func payments(orderId:) -> [Payment]; func recordPayment(orderId:method:amountCents:posReference:fiscalDocument:staffId:customerId:) -> UUID; func stampFiscalDocument(orderId:document:) }`.

- [ ] **Step 1: Write the failing integration test**

Create `Packages/EMCore/Tests/EMCoreTests/CheckoutRepositoryIntegrationTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct CheckoutRepositoryIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa1@dev.local", password: "dev-password")
        return client
    }

    @Test func recordsPaymentsAndClosesOrderWhenSettled() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let orders = OrderRepository(client: client)
        let lines = try await orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId
        let total = lines.reduce(0) { $0 + $1.unitPriceCents * $1.quantity }
        #expect(lines.first!.vatRate >= 0)   // snapshot presente

        let checkout = CheckoutRepository(client: client)
        _ = try await checkout.recordPayment(orderId: orderId, method: .contanti,
            amountCents: total / 2, posReference: nil, fiscalDocument: nil,
            staffId: nil, customerId: nil)
        #expect(try await checkout.payments(orderId: orderId).count == 1)
        #expect(try await TableRepository(client: client).tableStatus()
            .first { $0.name == "D1" }?.occupied == true)   // ancora aperto

        _ = try await checkout.recordPayment(orderId: orderId, method: .pos,
            amountCents: total - total / 2, posReference: "TXN", fiscalDocument: nil,
            staffId: nil, customerId: nil)
        try await checkout.stampFiscalDocument(orderId: orderId, document: "DOC")
        #expect(try await TableRepository(client: client).tableStatus()
            .first { $0.name == "D1" }?.occupied == false)   // saldato -> tavolo libero
    }
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter recordsPaymentsAndClosesOrderWhenSettled`
Expected: FAIL to compile — `CheckoutRepository`/`Payment`/`vatRate` missing.

- [ ] **Step 3: Add `vatRate` to `OrderLine`**

In `Packages/EMCore/Sources/EMCore/OrderModels.swift`, add to `OrderLine` (after `department`): the property `public let vatRate: Double` (doc: "L'aliquota IVA (es. `0.10`), congelata al momento dell'ordine per lo scontrino."), the `init` param `vatRate: Double,` (after `department: String,`) with `self.vatRate = vatRate`, and `case vatRate = "vat_rate"` in `CodingKeys`. Update every `#if DEBUG` factory that builds an `OrderLine` (and the `KitchenLine.preview` helper if it constructs one) to pass `vatRate: 0.10`.

- [ ] **Step 4: Add `Payment` + `CheckoutPaymentMethod`**

In the same file, after `KitchenLine`:

```swift
/// Il metodo di un ``Payment`` come persistito (schema §5). Distinto dal
/// `PaymentMethod` fiscale di EMHardwareKit: qui è il dato, là è come lo batte la RT.
public enum CheckoutPaymentMethod: String, Codable, Sendable, CaseIterable {
    case contanti, pos, altro
}

/// Un pagamento registrato su un ordine: metodo, importo, e i riferimenti che
/// rendono l'incasso tracciabile (transazione POS, numero documento fiscale).
public struct Payment: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let orderId: UUID
    public let method: CheckoutPaymentMethod
    public let amountCents: Int
    public let posReference: String?
    public let fiscalDocument: String?
    public let customerId: UUID?
    public let staffId: UUID?
    public let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, method
        case orderId = "order_id"
        case amountCents = "amount_cents"
        case posReference = "pos_reference"
        case fiscalDocument = "fiscal_document"
        case customerId = "customer_id"
        case staffId = "staff_id"
        case createdAt = "created_at"
    }
}
```

- [ ] **Step 5: Write `CheckoutRepository`**

Create `Packages/EMCore/Sources/EMCore/CheckoutRepository.swift`:

```swift
import Foundation
import Supabase

/// L'accesso agli incassi: legge i pagamenti di un ordine e ne registra di nuovi.
///
/// La registrazione passa dall'RPC `record_payment`, che chiude l'ordine (libera
/// il tavolo) quando la somma dei pagamenti raggiunge il totale: la verità del
/// "è pagato?" vive nel database, non nel client.
public struct CheckoutRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    /// I pagamenti registrati su un ordine, dal più vecchio.
    public func payments(orderId: UUID) async throws -> [Payment] {
        try await client.from("payments").select()
            .eq("order_id", value: orderId)
            .order("created_at").execute().value
    }

    /// Registra un pagamento; ritorna l'id creato. L'ordine si chiude da sé quando
    /// la somma dei pagamenti copre il totale.
    @discardableResult
    public func recordPayment(orderId: UUID, method: CheckoutPaymentMethod, amountCents: Int,
                              posReference: String?, fiscalDocument: String?,
                              staffId: UUID?, customerId: UUID?) async throws -> UUID {
        struct Params: Encodable {
            let p_order_id: UUID; let p_method: String; let p_amount_cents: Int
            let p_pos_reference: String?; let p_fiscal_document: String?
            let p_staff_id: UUID?; let p_customer_id: UUID?
        }
        return try await client.rpc("record_payment", params: Params(
            p_order_id: orderId, p_method: method.rawValue, p_amount_cents: amountCents,
            p_pos_reference: posReference, p_fiscal_document: fiscalDocument,
            p_staff_id: staffId, p_customer_id: customerId)).execute().value
    }

    /// Timbra il numero di documento fiscale sull'ultimo pagamento dell'ordine.
    public func stampFiscalDocument(orderId: UUID, document: String) async throws {
        struct Params: Encodable { let p_order_id: UUID; let p_document: String }
        _ = try await client.rpc("stamp_fiscal_document",
            params: Params(p_order_id: orderId, p_document: document)).execute()
    }
}
```

- [ ] **Step 6: Run the integration test**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter recordsPaymentsAndClosesOrderWhenSettled`
Expected: PASS. Then `swift test` (no EM_IT) — unit suite still green.

- [ ] **Step 7: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/OrderModels.swift \
        Packages/EMCore/Sources/EMCore/CheckoutRepository.swift \
        Packages/EMCore/Tests/EMCoreTests/CheckoutRepositoryIntegrationTests.swift
git commit -m "feat(core): Payment + CheckoutRepository (record_payment, vatRate snapshot)"
```

---

### Task 3: Checkout package — pure bill / split / fiscal logic

**Files:**
- Create: `Packages/Checkout/Package.swift`
- Create: `Packages/Checkout/Sources/Checkout/Bill.swift`
- Create: `Packages/Checkout/Sources/Checkout/Split.swift`
- Create: `Packages/Checkout/Sources/Checkout/FiscalMapping.swift`
- Create: `Packages/Checkout/Tests/CheckoutTests/BillSplitTests.swift`

**Interfaces:**
- Consumes: `EMCore.OrderLine`, `EMCore.Payment`, `EMCore.CheckoutPaymentMethod`, `EMHardwareKit.Money`, `EMHardwareKit.FiscalReceipt`, `EMHardwareKit.PaymentMethod`.
- Produces:
  - `struct Bill { init(lines: [OrderLine]); var lines: [BillItem]; var total: Money }`, `struct BillItem: Identifiable { id, name, quantity, unitPrice: Money, vatRate, total: Money }`.
  - `func outstanding(total: Money, payments: [Payment]) -> Money`.
  - `func splitEqually(_ amount: Money, ways: Int) -> [Money]` (sums exactly to `amount`).
  - `func subtotal(of lineIDs: Set<UUID>, in bill: Bill) -> Money`.
  - `func fiscalDepartment(forVat vat: Double) -> Int`, `func fiscalMethod(_ m: CheckoutPaymentMethod) -> PaymentMethod`, `func buildFiscalReceipt(bill: Bill, payments: [Payment]) -> FiscalReceipt`.

- [ ] **Step 1: Package manifest**

Create `Packages/Checkout/Package.swift`:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Checkout",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Checkout", targets: ["Checkout"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "Checkout", dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
    ]
)
```

> Confirm platform/settings match `Packages/OrderTaking/Package.swift`; copy any extra `swiftSettings` it carries.

- [ ] **Step 2: Write the failing tests**

Create `Packages/Checkout/Tests/CheckoutTests/BillSplitTests.swift`:

```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import Checkout

private func line(_ name: String, cents: Int, qty: Int, vat: Double = 0.10) -> OrderLine {
    OrderLine(id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name,
              unitPriceCents: cents, department: "cucina", vatRate: vat, quantity: qty,
              variants: [], note: nil, course: 1, status: .inviata, createdAt: Date())
}
private func pay(_ cents: Int, _ m: CheckoutPaymentMethod = .contanti) -> Payment {
    Payment(id: UUID(), orderId: UUID(), method: m, amountCents: cents,
            posReference: nil, fiscalDocument: nil, customerId: nil, staffId: nil, createdAt: Date())
}

struct BillTests {
    @Test func totalsTheLines() {
        let bill = Bill(lines: [line("A", cents: 1000, qty: 2), line("B", cents: 550, qty: 1)])
        #expect(bill.total == Money(cents: 2550))
    }
    @Test func outstandingSubtractsPayments() {
        let total = Money(cents: 2550)
        #expect(outstanding(total: total, payments: [pay(1000), pay(500)]) == Money(cents: 1050))
        #expect(outstanding(total: total, payments: [pay(2550)]) == .zero)
    }
    @Test func subtotalOfSelectedLines() {
        let a = line("A", cents: 1000, qty: 2), b = line("B", cents: 550, qty: 1)
        let bill = Bill(lines: [a, b])
        #expect(subtotal(of: [a.id], in: bill) == Money(cents: 2000))
        #expect(subtotal(of: [a.id, b.id], in: bill) == Money(cents: 2550))
    }
}

struct SplitTests {
    @Test func splitsEquallyAndDistributesRemainderExactly() {
        let parts = splitEqually(Money(cents: 1000), ways: 3)
        #expect(parts == [Money(cents: 334), Money(cents: 333), Money(cents: 333)])
        #expect(parts.reduce(Money.zero, +) == Money(cents: 1000))   // niente centesimo perso
    }
    @Test func splitByOneIsTheWholeAmount() {
        #expect(splitEqually(Money(cents: 777), ways: 1) == [Money(cents: 777)])
    }
}

struct FiscalTests {
    @Test func mapsVatToDepartmentAndMethods() {
        #expect(fiscalDepartment(forVat: 0.10) == 2)
        #expect(fiscalDepartment(forVat: 0.22) == 3)
        #expect(fiscalMethod(.contanti) == .contanti)
        #expect(fiscalMethod(.pos) == .elettronico)
        #expect(fiscalMethod(.altro) == .nonRiscosso)
    }
    @Test func buildsReceiptFromBillAndPayments() {
        let bill = Bill(lines: [line("Margherita", cents: 800, qty: 2, vat: 0.10)])
        let receipt = buildFiscalReceipt(bill: bill, payments: [pay(1600, .pos)])
        #expect(receipt.total == Money(cents: 1600))
        #expect(receipt.lines.first?.department == 2)
        #expect(receipt.payments == [FiscalReceipt.Payment(method: .elettronico, amount: Money(cents: 1600))])
    }
}
```

- [ ] **Step 3: Run to verify it fails**

Run: `cd Packages/Checkout && swift test`
Expected: FAIL to compile.

- [ ] **Step 4: Implement `Bill`**

Create `Packages/Checkout/Sources/Checkout/Bill.swift`:

```swift
import Foundation
import EMCore
import EMHardwareKit

/// Una voce del conto: una riga d'ordine vista dalla cassa.
public struct BillItem: Identifiable, Sendable, Equatable {
    public let id: UUID          // order_line id
    public let name: String
    public let quantity: Int
    public let unitPrice: Money
    public let vatRate: Double
    public var total: Money { Money(cents: unitPrice.cents * quantity) }
}

/// Il conto di un ordine: le sue righe e il totale.
public struct Bill: Sendable, Equatable {
    public let lines: [BillItem]
    public init(lines: [OrderLine]) {
        self.lines = lines.map {
            BillItem(id: $0.id, name: $0.itemName, quantity: $0.quantity,
                     unitPrice: Money(cents: $0.unitPriceCents), vatRate: $0.vatRate)
        }
    }
    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

/// Quanto resta da incassare: totale meno i pagamenti già registrati.
public func outstanding(total: Money, payments: [Payment]) -> Money {
    total - payments.reduce(Money.zero) { $0 + Money(cents: $1.amountCents) }
}

/// Il subtotale delle righe selezionate (split "per consumazione").
public func subtotal(of lineIDs: Set<UUID>, in bill: Bill) -> Money {
    bill.lines.filter { lineIDs.contains($0.id) }.reduce(Money.zero) { $0 + $1.total }
}
```

- [ ] **Step 5: Implement `Split`**

Create `Packages/Checkout/Sources/Checkout/Split.swift`:

```swift
import Foundation
import EMHardwareKit

/// Divide un importo in `ways` quote intere di centesimi che sommano ESATTAMENTE
/// all'originale: il resto (centesimi non divisibili) va sulle prime quote, così
/// "10,00 in 3" fa 3,34 + 3,33 + 3,33 e non si perde un centesimo alla romana.
public func splitEqually(_ amount: Money, ways n: Int) -> [Money] {
    precondition(n > 0, "il numero di quote deve essere positivo")
    let base = amount.cents / n
    let remainder = amount.cents % n
    return (0..<n).map { Money(cents: base + ($0 < remainder ? 1 : 0)) }
}
```

- [ ] **Step 6: Implement `FiscalMapping`**

Create `Packages/Checkout/Sources/Checkout/FiscalMapping.swift`:

```swift
import Foundation
import EMCore
import EMHardwareKit

/// L'aliquota IVA (dato) mappata sul reparto fiscale della RT (configurazione del
/// dispositivo). Le aliquote italiane comuni per la ristorazione; il default cade
/// sul 22%.
// ponytail: mappa fissa v1; se il locale configura reparti diversi, renderla un dato di postazione.
public func fiscalDepartment(forVat vat: Double) -> Int {
    switch vat {
    case 0.04: 1
    case 0.10: 2
    case 0.22: 3
    default:   3
    }
}

/// Il metodo persistito (dato) tradotto nel metodo fiscale della RT.
public func fiscalMethod(_ method: CheckoutPaymentMethod) -> PaymentMethod {
    switch method {
    case .contanti: .contanti
    case .pos:      .elettronico
    case .altro:    .nonRiscosso
    }
}

/// Costruisce il documento commerciale da battere: le righe del conto con il loro
/// reparto fiscale, e i pagamenti registrati tradotti nei metodi della RT.
public func buildFiscalReceipt(bill: Bill, payments: [Payment]) -> FiscalReceipt {
    FiscalReceipt(
        lines: bill.lines.map {
            FiscalReceipt.Line(description: $0.name, quantity: $0.quantity,
                               unitPrice: $0.unitPrice,
                               department: fiscalDepartment(forVat: $0.vatRate))
        },
        payments: payments.map {
            FiscalReceipt.Payment(method: fiscalMethod($0.method),
                                  amount: Money(cents: $0.amountCents))
        })
}
```

- [ ] **Step 7: Run the tests**

Run: `cd Packages/Checkout && swift test`
Expected: PASS (Bill/Split/Fiscal suites).

- [ ] **Step 8: Commit**

```bash
git add Packages/Checkout/Package.swift Packages/Checkout/Sources Packages/Checkout/Tests
git commit -m "feat(checkout): package Checkout — conto, split alla romana esatto, mapping fiscale"
```

---

### Task 4: Checkout — `CheckoutModel` orchestration

**Files:**
- Create: `Packages/Checkout/Sources/Checkout/CheckoutModel.swift`
- Create: `Packages/Checkout/Tests/CheckoutTests/CheckoutModelIntegrationTests.swift`
- Modify: `scripts/verify.sh` (add Checkout integration run)

**Interfaces:**
- Consumes: `EMCore` (`OrderRepository.lines`, `CheckoutRepository`), `EMHardwareKit` (`FiscalRegister`, `PaymentTerminal`, `Money`, `PaymentOutcome`, `FiscalOutcome`), Task 3 pure logic.
- Produces: `@MainActor @Observable final class CheckoutModel` with `init(client:orderId:staffId:fiscal:terminal:)` where `fiscal: any FiscalRegister`, `terminal: (any PaymentTerminal)?`; `bill`, `payments`, `var outstanding: Money`, `func load()`, `func takeCash(_:) async`, `func takeElectronic(_:manualReference:) async -> PaymentOutcome`, `func settle() async throws`, `private(set) var lastError: String?`.

- [ ] **Step 1: Write the failing integration test**

Create `Packages/Checkout/Tests/CheckoutTests/CheckoutModelIntegrationTests.swift`:

```swift
import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import Checkout

let checkoutIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

/// Una RT finta: registra i documenti battuti e assegna numeri progressivi.
final class FakeFiscalRegister: FiscalRegister, @unchecked Sendable {
    private(set) var receipts: [FiscalReceipt] = []
    func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
        receipts.append(r); return FiscalOutcome(documentNumber: "DOC-\(receipts.count)")
    }
    func dailyClose() async throws {}
    func checkHealth() async throws {}
}

@Suite(.enabled(if: checkoutIntegrationEnabled), .serialized)
@MainActor
struct CheckoutModelIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa1@dev.local", password: "dev-password")
        return client
    }

    @Test func settlesWholeBillWithCashAndBatchesOneFiscalReceipt() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let lines = try await OrderRepository(client: client).submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId

        let fake = FakeFiscalRegister()
        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: fake, terminal: nil)
        await model.load()
        #expect(model.outstanding == model.bill.total)
        await model.takeCash(model.outstanding)          // paga tutto in contanti
        #expect(model.outstanding == .zero)
        try await model.settle()                         // batte lo scontrino, chiude il conto
        #expect(fake.receipts.count == 1)
        #expect(fake.receipts.first?.total == model.bill.total)
        #expect(try await TableRepository(client: client).tableStatus()
            .first { $0.name == "D2" }?.occupied == false)
    }
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd Packages/Checkout && EM_IT=1 swift test --filter settlesWholeBillWithCashAndBatchesOneFiscalReceipt`
Expected: FAIL to compile — `CheckoutModel` missing.

- [ ] **Step 3: Implement `CheckoutModel`**

Create `Packages/Checkout/Sources/Checkout/CheckoutModel.swift`:

```swift
import Foundation
import Observation
import EMCore
import EMHardwareKit

/// Il modello del conto alla cassa: carica righe e pagamenti, incassa (contanti o
/// elettronico, con o senza terminale), e al saldo batte UN documento fiscale,
/// timbrandone il numero, e il conto si chiude.
///
/// Un solo scontrino per ordine in v1: i pagamenti (anche split/misti) diventano
/// le righe pagamento del documento battuto al saldo. Il POS reale si usa quando
/// `terminal` è presente; altrimenti l'esito elettronico si registra a mano.
@MainActor
@Observable
public final class CheckoutModel {
    public private(set) var bill = Bill(lines: [])
    public private(set) var payments: [Payment] = []
    public private(set) var lastError: String?

    private let orderId: UUID
    private let staffId: UUID?
    private let orders: OrderRepository
    private let checkout: CheckoutRepository
    private let fiscal: any FiscalRegister
    private let terminal: (any PaymentTerminal)?

    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?) {
        self.orderId = orderId
        self.staffId = staffId
        self.orders = OrderRepository(client: client)
        self.checkout = CheckoutRepository(client: client)
        self.fiscal = fiscal
        self.terminal = terminal
    }

    /// Quanto resta da incassare.
    public var outstanding: Money { Checkout.outstanding(total: bill.total, payments: payments) }

    /// Carica righe e pagamenti dell'ordine.
    public func load() async {
        do {
            bill = Bill(lines: try await orders.lines(orderId: orderId))
            payments = try await checkout.payments(orderId: orderId)
        } catch { lastError = String(describing: error) }
    }

    /// Incassa una quota in contanti.
    public func takeCash(_ amount: Money) async {
        await record(method: .contanti, amount: amount, posReference: nil)
    }

    /// Incassa una quota elettronica. Con un terminale configurato la manda al POS
    /// (importo non ridigitato); l'esito decide se si registra. Senza terminale
    /// (POS manuale) si registra come approvata col riferimento passato.
    /// - Returns: L'esito del terminale, o `.approved` (manuale).
    @discardableResult
    public func takeElectronic(_ amount: Money, manualReference: String? = nil) async -> PaymentOutcome {
        let outcome: PaymentOutcome
        if let terminal {
            do { outcome = try await terminal.pay(amount) }
            catch let e as HardwareError { lastError = e.displayMessage; return .declined(reason: e.displayMessage) }
            catch { lastError = String(describing: error); return .declined(reason: "terminale non raggiungibile") }
        } else {
            outcome = .approved(reference: manualReference ?? "manuale")
        }
        if case .approved(let ref) = outcome {
            await record(method: .pos, amount: amount, posReference: ref)
        }
        return outcome
    }

    /// Batte lo scontrino di tutto il conto e ne timbra il numero. Solo a saldo.
    public func settle() async throws {
        guard outstanding <= .zero else { throw CheckoutError.notFullyPaid(missing: outstanding) }
        let receipt = buildFiscalReceipt(bill: bill, payments: payments)
        let out = try await fiscal.receipt(receipt)     // errori fiscali risalgono al chiamante
        try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
        await load()
    }

    private func record(method: CheckoutPaymentMethod, amount: Money, posReference: String?) async {
        guard amount.cents > 0 else { return }
        do {
            _ = try await checkout.recordPayment(
                orderId: orderId, method: method, amountCents: amount.cents,
                posReference: posReference, fiscalDocument: nil,
                staffId: staffId, customerId: nil)
            payments = try await checkout.payments(orderId: orderId)
        } catch { lastError = String(describing: error) }
    }
}

public enum CheckoutError: Error, Equatable { case notFullyPaid(missing: Money) }
```

- [ ] **Step 4: Run the integration test**

Run: `cd Packages/Checkout && EM_IT=1 swift test --filter settlesWholeBillWithCashAndBatchesOneFiscalReceipt`
Expected: PASS.

- [ ] **Step 5: Wire into verify.sh**

In `scripts/verify.sh`, EM_IT block, after the KitchenDisplay integration line:

```bash
  (cd Packages/KitchenDisplay && EM_IT=1 swift test)
  (cd Packages/Checkout && EM_IT=1 swift test)
```

- [ ] **Step 6: Commit**

```bash
git add Packages/Checkout/Sources/Checkout/CheckoutModel.swift \
        Packages/Checkout/Tests/CheckoutTests/CheckoutModelIntegrationTests.swift \
        scripts/verify.sh
git commit -m "feat(checkout): CheckoutModel — incasso contanti/elettronico e scontrino al saldo"
```

---

### Task 5: Checkout — SwiftUI views

**Files:**
- Create: `Packages/Checkout/Sources/Checkout/CheckoutView.swift`
- Create: `Packages/Checkout/Sources/Checkout/SplitControls.swift`

**Interfaces:**
- Consumes: `CheckoutModel`, `Bill`, `splitEqually`, `Money`, `EMCore.SupabaseClient`, `FiscalRegister`, `PaymentTerminal`.
- Produces: `public struct CheckoutView: View { init(client:orderId:staffId:fiscal:terminal:) }`.

- [ ] **Step 1: Bill + payment view**

Create `Packages/Checkout/Sources/Checkout/CheckoutView.swift`:

```swift
import SwiftUI
import EMCore
import EMHardwareKit

/// Il conto alla cassa: righe, quanto resta, e i modi per incassare. Il "resta" si
/// aggiorna a ogni pagamento; a saldo zero si batte lo scontrino e il tavolo si libera.
public struct CheckoutView: View {
    @State private var model: CheckoutModel
    @State private var splitWays = 2
    @State private var showSettled = false

    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?) {
        _model = State(initialValue: CheckoutModel(client: client, orderId: orderId,
            staffId: staffId, fiscal: fiscal, terminal: terminal))
    }

    public var body: some View {
        List {
            Section("Conto") {
                ForEach(model.bill.lines) { item in
                    HStack {
                        Text("\(item.quantity)× \(item.name)")
                        Spacer()
                        Text("€ \(item.total.formatted())").monospacedDigit()
                    }
                }
            }
            Section {
                HStack {
                    Text("Resta").font(.headline)
                    Spacer()
                    Text("€ \(model.outstanding.formatted())")
                        .font(.title2.bold()).monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            if model.outstanding > .zero {
                Section("Incassa") {
                    Button("Contanti — tutto (€ \(model.outstanding.formatted()))") {
                        Task { await model.takeCash(model.outstanding) }
                    }
                    Button("Elettronico — tutto (€ \(model.outstanding.formatted()))") {
                        Task { await model.takeElectronic(model.outstanding) }
                    }
                    SplitControls(outstanding: model.outstanding, ways: $splitWays) { quota, method in
                        Task {
                            if method == .contanti { await model.takeCash(quota) }
                            else { await model.takeElectronic(quota) }
                        }
                    }
                }
            } else {
                Section {
                    Button("Batti scontrino e chiudi") {
                        Task {
                            do { try await model.settle(); showSettled = true }
                            catch { /* model.lastError mostrato sotto */ }
                        }
                    }.buttonStyle(.borderedProminent)
                }
            }
            if let err = model.lastError {
                Section { Text(err).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Cassa")
        .task { await model.load() }
        .alert("Conto chiuso", isPresented: $showSettled) {
            Button("OK", role: .cancel) {}
        } message: { Text("Scontrino battuto, tavolo liberato.") }
    }
}
```

- [ ] **Step 2: Split controls (alla romana)**

Create `Packages/Checkout/Sources/Checkout/SplitControls.swift`:

```swift
import SwiftUI
import EMCore
import EMHardwareKit

/// I controlli "alla romana": scegli in quanti, e paga UNA quota per volta col
/// metodo scelto. Le quote sommano esatte (resto sulle prime), da `splitEqually`.
struct SplitControls: View {
    let outstanding: Money
    @Binding var ways: Int
    let onPay: (Money, CheckoutPaymentMethod) -> Void

    private var quota: Money { splitEqually(outstanding, ways: max(1, ways)).first ?? outstanding }

    var body: some View {
        Stepper("Alla romana in \(ways)", value: $ways, in: 2...12)
        HStack {
            Text("Quota € \(quota.formatted())").monospacedDigit()
            Spacer()
            Button("Contanti") { onPay(quota, .contanti) }
            Button("Elettronico") { onPay(quota, .pos) }
        }
    }
}

#if DEBUG
#Preview("Alla romana") {
    @Previewable @State var ways = 3
    return Form {
        SplitControls(outstanding: Money(cents: 1000), ways: $ways) { _, _ in }
    }
}
#endif
```

- [ ] **Step 3: Build the package**

Run: `cd Packages/Checkout && swift build && swift test`
Expected: build succeeds; unit suites pass (integration skipped without `EM_IT`).

- [ ] **Step 4: Commit**

```bash
git add Packages/Checkout/Sources/Checkout/CheckoutView.swift \
        Packages/Checkout/Sources/Checkout/SplitControls.swift
git commit -m "feat(checkout): viste conto + incasso + alla romana"
```

---

### Task 6: App composition — the `cassa` role checks out a table

**Files:**
- Modify: `project.yml` (add `Checkout` package + dependency, mirror `KitchenDisplay`)
- Modify: `App/RoleShellView.swift` (add a `.conti` section for `cassa` → a bill-picker)
- Create: `App/Sections/ContiView.swift` (open-tables list → `CheckoutView`)
- Modify: `App/HardwareComposer.swift` (expose the station's `FiscalRegister` + optional `PaymentTerminal`)

**Interfaces:**
- Consumes: `Checkout.CheckoutView`, the `HardwareRegistry`/composer for the station's fiscal device + terminal, `EMCore.TableRepository` for open tables.
- Produces: a working `cassa` flow: pick an occupied table → its `CheckoutView`.

- [ ] **Step 1: Register the package**

In `project.yml`, add `Checkout` next to `KitchenDisplay` (in `packages:` and the app target `dependencies:`), then `xcodegen generate`.

- [ ] **Step 2: Open-tables picker → checkout**

Create `App/Sections/ContiView.swift`:

```swift
import SwiftUI
import EMCore
import EMHardwareKit
import Checkout

/// La lista dei tavoli occupati per la cassa: un tap apre il conto da chiudere.
/// Il registratore fiscale (e l'eventuale POS) arrivano dalla composizione hardware.
struct ContiView: View {
    let client: SupabaseClient
    let staff: Staff
    let fiscal: any FiscalRegister
    let terminal: (any PaymentTerminal)?

    @State private var tables: [TableStatus] = []
    @State private var loading = false

    private var occupied: [TableStatus] { tables.filter(\.occupied) }

    var body: some View {
        List(occupied) { t in
            if let orderId = t.orderId {
                NavigationLink(value: orderId) {
                    HStack {
                        Text(t.name).font(.headline)
                        Spacer()
                        if let covers = t.covers { Text("\(covers) coperti").foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .overlay { if occupied.isEmpty {
            ContentUnavailableView("Nessun conto aperto", systemImage: "eurosign.circle")
        } }
        .navigationDestination(for: UUID.self) { orderId in
            CheckoutView(client: client, orderId: orderId, staffId: staff.id,
                         fiscal: fiscal, terminal: terminal)
        }
        .navigationTitle("Conti")
        .toolbar { RefreshButton(isLoading: loading) { Task { await load() } } }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let s = try? await TableRepository(client: client).tableStatus() { tables = s }
    }
}
```

- [ ] **Step 3: Wire the section into the role shell**

In `App/RoleShellView.swift`: add `case conti = "conti"` to `RoleSection` (title "Conti", icon "creditcard"), add it to `forRole(.cassa)` → `[.incasso, .conti]`, and in `content(for:)` add `case .conti: ContiView(client: model.client, staff: staff, fiscal: <fiscal>, terminal: <terminal>)`, importing `Checkout`. Source `fiscal`/`terminal` from the hardware composer (Step 4).

- [ ] **Step 4: Expose fiscal + terminal from the composer**

In `App/HardwareComposer.swift`, add accessors resolving the configured `FiscalRegister` (the Epson RT from the registry) and the optional `PaymentTerminal` (`try? registry.paymentTerminal()` → `nil` today = "POS manuale"). Follow the existing `HardwareAdminView`/registry wiring for how devices are built for a station.

- [ ] **Step 5: Build the app**

Run:
```bash
xcodegen generate && xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'generic/platform=iOS Simulator' build | tail -3
```
Expected: `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Full verification + manual smoke**

Run: `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`.
Then boot `iPad Pro 11-inch (M4)`, run a `cassa` station, open a table with a submitted order, split alla romana, pay the parts (cash + electronic-manual), settle → confirm the fiscal receipt and that the table frees. `simctl io` can't tap; a full automated UI check would need a temporary XCUITest harness — the money/split/fiscal logic is unit- + integration-tested, the pixels are a manual check.

- [ ] **Step 7: Commit**

```bash
git add project.yml App/RoleShellView.swift App/Sections/ContiView.swift App/HardwareComposer.swift
git commit -m "feat(app): il ruolo cassa apre e chiude i conti (Checkout)"
```

---

## Completion checklist

- [ ] Ogni Task 1–6 ha commit e review task-scoped pulita.
- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (incl. `PAYMENTS DB OK` e la suite di integrazione Checkout).
- [ ] Split alla romana: le quote sommano **esatte** al totale (test del resto). Nessun centesimo perso o inventato.
- [ ] Un pagamento parziale lascia il conto aperto; il saldo (contanti/pos/misto) chiude l'ordine e libera il tavolo.
- [ ] Lo scontrino fiscale riporta reparto (IVA) e metodi corretti; un errore fiscale/POS risale con ritenta, mai silenzio (§10).
- [ ] Aggiornare `.superpowers/sdd/progress.md`: Piano 5 da "DA FARE" a "CHIUSO", con i neo trovati eseguendo davvero.

## Out of scope (dichiarato, non è debito nascosto)

- **Loyalty** (tessere, punti, sconto a riscatto): è il Piano 7. `payments.customer_id` è già pronto (nullo per ora); lo scan tessera alla cassa si aggancia lì.
- **Driver POS reale**: il terminale concreto si scrive quando il modello del locale è noto (§7). Fino ad allora `terminal` è `nil` e l'esito elettronico si registra a mano — il servizio non si blocca.
- **Sconti**: modellati minimalmente come importo non riscosso (metodo `altro` → `nonRiscosso` fiscale) dietro permesso; una tabella sconti dedicata con causale/reportistica si aggiunge se il titolare la chiede.
- **Split per quantità parziale di riga** (mezzo piatto a testa): v1 divide per riga intera (per consumazione) o per importo/romana. Il taglio a metà riga si aggiunge se serve.
- **Uno scontrino per pagatore** (romana con documenti separati): v1 batte UN documento per ordine coi pagamenti come righe. I documenti per-pagatore sono un'estensione fiscale successiva.
- **Canali asporto/delivery** alla cassa: il flusso è lo stesso (l'ordine ha già un `channel`), ma le regole delivery (chi incassa) arrivano col Piano 8.
