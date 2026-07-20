# easymanager Piano 2 — Layer hardware (protocolli + driver Epson)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dare a easymanager un layer hardware in cui aggiungere o togliere una marca di stampante, cassa o POS costa un package e una riga di configurazione — con il primo driver reale (Epson, comande e registratore telematico) pilotato via XML su HTTP, senza SDK.

**Architecture:** `EMHardwareKit` contiene **solo** protocolli e tipi valore (`ReceiptPrinter`, `FiscalRegister`, `PaymentTerminal`, `BarcodeSource`) più un `HardwareRegistry` che risolve, per reparto, quale dispositivo usare. Le implementazioni concrete vivono in package separati: `EMEpsonEPOS` è il primo. Nessun'altra parte dell'app sa che marca c'è dietro. I driver Epson parlano i due dialetti XML di Epson su HTTP (`ePOS-Print` per le comande, `Fiscal ePOS-Print` per la RT), quindi si testano contro un finto server HTTP locale senza hardware.

**Tech Stack:** Swift 6 (strict concurrency), Foundation `URLSession`, Swift Testing, `Network`/`NWListener` per il finto server nei test, Supabase (tabella `devices`), SwiftUI per il pannello admin.

## Global Constraints

- iOS **17.0** minimo; app universale iPhone/iPad. `swift-tools-version: 6.0` in ogni `Package.swift`, con `.iOS(.v17)` e `.macOS(.v14)` così `swift test` gira su Mac.
- `EMHardwareKit` **non dipende da nulla** — né da `EMCore`, né da `supabase-swift`, né da SwiftUI. È il contratto, e deve poter essere importato da chiunque.
- `EMEpsonEPOS` dipende **solo** da `EMHardwareKit`. Nessun SDK Epson, nessuna libreria XML di terze parti.
- Nessuna nuova dipendenza esterna nell'intero progetto. L'unica ammessa resta `supabase-swift`, solo in `EMCore`.
- Gli importi sono **interi in centesimi**, mai `Double`: il denaro non passa per la virgola mobile.
- Identificatori Postgres in snake_case; un solo ristorante, nessuna colonna di tenant.
- Ogni messaggio di commit termina con: `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`
- Directory di lavoro: `/Users/zens/easymanager`, sul branch `feat/plan-2-hardware`, mai su `main`.

**Stato di partenza (Piano 1):** monorepo XcodeGen con target `EasyManager` (sorgenti in `App/`), package `EMCore` ed `EMDesignSystem`, schema Supabase con `stations`/`staff`/`menu_*`, `scripts/verify.sh` e `scripts/check_db.sh` funzionanti. `EMCore` ri-esporta Supabase (`Exports.swift`). Login di sviluppo: `admin@dev.local` / `dev-password`, PIN Titolare `9999`.

---

### Task 1: EMHardwareKit — tipi valore e protocolli

**Files:**
- Create: `Packages/EMHardwareKit/Package.swift`
- Create: `Packages/EMHardwareKit/Sources/EMHardwareKit/Money.swift`
- Create: `Packages/EMHardwareKit/Sources/EMHardwareKit/PrintJob.swift`
- Create: `Packages/EMHardwareKit/Sources/EMHardwareKit/FiscalReceipt.swift`
- Create: `Packages/EMHardwareKit/Sources/EMHardwareKit/Devices.swift`
- Create: `Packages/EMHardwareKit/Tests/EMHardwareKitTests/MoneyTests.swift`

**Interfaces:**
- Produces: `Money` (centesimi interi, `formatted()`, `xmlValue`); `PrintJob` + `.Line` + `.Emphasis`; `FiscalReceipt` + `.Line` + `.Payment`; `PaymentMethod`; `FiscalOutcome`; `PaymentOutcome`; `HardwareError`; i quattro protocolli `ReceiptPrinter`, `FiscalRegister`, `PaymentTerminal`, `BarcodeSource`. Tutto ciò che i Task 2-6 e i piani successivi consumano.

- [ ] **Step 1: Crea il package**

`Packages/EMHardwareKit/Package.swift`:
```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMHardwareKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMHardwareKit", targets: ["EMHardwareKit"])],
    targets: [
        .target(name: "EMHardwareKit"),
        .testTarget(name: "EMHardwareKitTests", dependencies: ["EMHardwareKit"]),
    ]
)
```

- [ ] **Step 2: Scrivi il test di `Money` (fallisce: il tipo non esiste)**

`Packages/EMHardwareKit/Tests/EMHardwareKitTests/MoneyTests.swift`:
```swift
import Testing
@testable import EMHardwareKit

@Test func formatsWholeAndFractionalAmounts() {
    #expect(Money(cents: 800).formatted() == "8,00")
    #expect(Money(cents: 1250).formatted() == "12,50")
    #expect(Money(cents: 5).formatted() == "0,05")
    #expect(Money(cents: 0).formatted() == "0,00")
}

@Test func sumsWithoutFloatingPointDrift() {
    let total = [Money(cents: 10), Money(cents: 20), Money(cents: 5)]
        .reduce(Money.zero, +)
    #expect(total.cents == 35)
}

@Test func formatsForXMLWithDotSeparator() {
    // Il protocollo Epson vuole il punto, la sala vuole la virgola.
    #expect(Money(cents: 1250).xmlValue == "12.50")
    #expect(Money(cents: 5).xmlValue == "0.05")
}
```

- [ ] **Step 3: Verifica che fallisca**

Run: `cd Packages/EMHardwareKit && swift test`
Expected: FAIL — `cannot find 'Money' in scope`.

- [ ] **Step 4: Implementa i tipi valore**

`Packages/EMHardwareKit/Sources/EMHardwareKit/Money.swift`:
```swift
import Foundation

/// Importo in centesimi interi. Il denaro non passa mai per la virgola mobile.
public struct Money: Sendable, Equatable, Hashable, Comparable {
    public let cents: Int
    public init(cents: Int) { self.cents = cents }
    public static let zero = Money(cents: 0)

    /// Formato da mostrare in sala e da stampare: virgola decimale.
    public func formatted() -> String {
        let sign = cents < 0 ? "-" : ""
        let value = Swift.abs(cents)
        return "\(sign)\(value / 100),\(String(format: "%02d", value % 100))"
    }

    /// Formato richiesto dai protocolli Epson: punto decimale.
    public var xmlValue: String {
        let sign = cents < 0 ? "-" : ""
        let value = Swift.abs(cents)
        return "\(sign)\(value / 100).\(String(format: "%02d", value % 100))"
    }

    public static func + (a: Money, b: Money) -> Money { Money(cents: a.cents + b.cents) }
    public static func - (a: Money, b: Money) -> Money { Money(cents: a.cents - b.cents) }
    public static func < (a: Money, b: Money) -> Bool { a.cents < b.cents }
}
```

`Packages/EMHardwareKit/Sources/EMHardwareKit/PrintJob.swift`:
```swift
import Foundation

/// Una comanda o un preconto da mandare a una stampante termica non fiscale.
/// Descrive *cosa* stampare, non come: la resa è affare del driver.
public struct PrintJob: Sendable, Equatable {
    public var title: String
    public var subtitle: String?
    public var lines: [Line]
    public var cutAtEnd: Bool

    public init(title: String, subtitle: String? = nil,
                lines: [Line], cutAtEnd: Bool = true) {
        self.title = title
        self.subtitle = subtitle
        self.lines = lines
        self.cutAtEnd = cutAtEnd
    }

    public struct Line: Sendable, Equatable {
        public var text: String
        /// Quantità stampata a sinistra del testo, se presente.
        public var quantity: Int?
        public var emphasis: Emphasis
        /// Rientro: usato per varianti e note sotto il piatto.
        public var indented: Bool

        public init(text: String, quantity: Int? = nil,
                    emphasis: Emphasis = .normal, indented: Bool = false) {
            self.text = text
            self.quantity = quantity
            self.emphasis = emphasis
            self.indented = indented
        }
    }

    public enum Emphasis: Sendable, Equatable { case normal, big, small }
}
```

`Packages/EMHardwareKit/Sources/EMHardwareKit/FiscalReceipt.swift`:
```swift
import Foundation

/// Documento commerciale da battere su un registratore telematico.
public struct FiscalReceipt: Sendable, Equatable {
    public var lines: [Line]
    public var payments: [Payment]

    public init(lines: [Line], payments: [Payment]) {
        self.lines = lines
        self.payments = payments
    }

    public struct Line: Sendable, Equatable {
        public var description: String
        public var quantity: Int
        public var unitPrice: Money
        /// Reparto fiscale della RT: rappresenta l'aliquota IVA configurata sul
        /// dispositivo. NON è il reparto di produzione (cucina/pizzeria/bar).
        public var department: Int

        public init(description: String, quantity: Int, unitPrice: Money, department: Int) {
            self.description = description
            self.quantity = quantity
            self.unitPrice = unitPrice
            self.department = department
        }

        public var total: Money { Money(cents: unitPrice.cents * quantity) }
    }

    public struct Payment: Sendable, Equatable {
        public var method: PaymentMethod
        public var amount: Money

        public init(method: PaymentMethod, amount: Money) {
            self.method = method
            self.amount = amount
        }
    }

    public var total: Money { lines.reduce(Money.zero) { $0 + $1.total } }
}

public enum PaymentMethod: String, Sendable, Equatable, CaseIterable {
    case contanti, elettronico, nonRiscosso
}

/// Esito di uno scontrino andato a buon fine.
public struct FiscalOutcome: Sendable, Equatable {
    public var documentNumber: String
    public var zNumber: String?

    public init(documentNumber: String, zNumber: String? = nil) {
        self.documentNumber = documentNumber
        self.zNumber = zNumber
    }
}

/// Esito di un pagamento su POS.
public enum PaymentOutcome: Sendable, Equatable {
    case approved(reference: String)
    case declined(reason: String)
    case cancelled
}
```

`Packages/EMHardwareKit/Sources/EMHardwareKit/Devices.swift`:
```swift
import Foundation

/// Errori che ogni driver deve saper produrre. La sala non deve mai vedere un
/// fallimento muto: ogni caso qui sotto ha un messaggio mostrabile.
public enum HardwareError: Error, Sendable, Equatable {
    case notReachable(host: String)
    case paperOut
    case coverOpen
    case deviceBusy
    case rejected(code: String, message: String)
    case malformedResponse(String)

    public var displayMessage: String {
        switch self {
        case .notReachable(let host): "Dispositivo non raggiungibile (\(host))"
        case .paperOut: "Carta finita"
        case .coverOpen: "Coperchio aperto"
        case .deviceBusy: "Dispositivo occupato"
        case .rejected(let code, let message): "Rifiutato dal dispositivo [\(code)]: \(message)"
        case .malformedResponse(let detail): "Risposta non comprensibile: \(detail)"
        }
    }
}

/// Stampante termica non fiscale: comande e preconti.
public protocol ReceiptPrinter: Sendable {
    func print(_ job: PrintJob) async throws
    /// Verifica raggiungibilità e stato, per il pannello admin.
    func checkHealth() async throws
}

/// Registratore telematico: scontrini e chiusura giornaliera.
public protocol FiscalRegister: Sendable {
    func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome
    func dailyClose() async throws
    func checkHealth() async throws
}

/// Terminale di pagamento: riceve l'importo e restituisce l'esito.
public protocol PaymentTerminal: Sendable {
    func pay(_ amount: Money) async throws -> PaymentOutcome
}

/// Sorgente di codici a barre / QR (camera oggi, lettori fisici domani).
public protocol BarcodeSource: Sendable {
    var codes: AsyncStream<String> { get }
}
```

- [ ] **Step 5: Verifica che passi**

Run: `cd Packages/EMHardwareKit && swift test`
Expected: PASS (3 test).

- [ ] **Step 6: Commit**

```bash
git add Packages/EMHardwareKit
git commit -m "feat(hardware): protocolli e tipi valore del layer hardware

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 2: Anagrafica dispositivi su Supabase + HardwareRegistry

**Files:**
- Create: `supabase/migrations/00002_devices.sql`
- Modify: `supabase/seed.sql` (aggiungi i dispositivi in fondo)
- Modify: `scripts/check_db.sh` (aggiungi i due controlli sui dispositivi)
- Create: `Packages/EMHardwareKit/Sources/EMHardwareKit/HardwareRegistry.swift`
- Create: `Packages/EMHardwareKit/Tests/EMHardwareKitTests/HardwareRegistryTests.swift`

**Interfaces:**
- Consumes: i protocolli del Task 1.
- Produces: tabella `devices`; `DeviceHealth`; `HardwareRegistry` actor con `registerPrinter(_:department:)`, `registerFiscalRegister(_:)`, `registerPaymentTerminal(_:)`, `receiptPrinter(department:)`, `fiscalRegister()`, `paymentTerminal()`, `allHealth()`.

- [ ] **Step 1: Scrivi la migrazione**

`supabase/migrations/00002_devices.sql`:
```sql
-- Anagrafica dei dispositivi fisici del locale. Aggiungere una marca significa
-- aggiungere un package driver e una riga qui: nient'altro nell'app cambia.
create table devices (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind text not null check (kind in ('receipt_printer','fiscal_register','payment_terminal')),
  driver text not null,
  host text not null,
  department text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Un solo registratore fiscale attivo per volta: due RT accese insieme
-- spaccherebbero i corrispettivi su due dispositivi.
create unique index devices_single_active_fiscal
  on devices ((true)) where kind = 'fiscal_register' and active;

alter table devices enable row level security;

grant select, insert, update, delete on devices to authenticated;
revoke truncate, trigger, references on devices from anon, authenticated;

create policy read_devices on devices for select to authenticated using (true);
create policy admin_write_devices on devices for all to authenticated
  using (station_role() = 'admin') with check (station_role() = 'admin');

-- printer_map su stations non serve piu': il routing sta in devices.department.
alter table stations drop column printer_map;
```

- [ ] **Step 2: Aggiungi i dispositivi al seed**

Aggiungi in fondo a `supabase/seed.sql`:
```sql
insert into devices (name, kind, driver, host, department) values
  ('Stampante cucina',   'receipt_printer', 'epson_epos',   '192.168.1.51', 'cucina'),
  ('Stampante pizzeria', 'receipt_printer', 'epson_epos',   '192.168.1.52', 'pizzeria'),
  ('Stampante bar',      'receipt_printer', 'epson_epos',   '192.168.1.53', 'bar'),
  ('Cassa fiscale',      'fiscal_register', 'epson_fiscal', '192.168.1.50', null);
```

- [ ] **Step 3: Estendi il check del DB**

Aggiungi a `scripts/check_db.sh`, nella stessa forma che il file già usa per gli altri controlli (deve fallire con exit non-zero se il valore non corrisponde):
- `select count(*) from devices` deve dare `4`
- `select count(*) from devices where kind='fiscal_register' and active` deve dare `1`

- [ ] **Step 4: Applica e verifica, incluso il vincolo**

Run:
```bash
cd /Users/zens/easymanager && supabase db reset && ./scripts/check_db.sh
```
Expected: `DB OK`.

Poi verifica che l'indice unico morda davvero:
```bash
DB=$(docker ps --filter name=supabase_db --format '{{.Names}}' | head -1)
docker exec -i "$DB" psql -U postgres -d postgres -c \
  "insert into devices (name,kind,driver,host) values ('RT bis','fiscal_register','epson_fiscal','1.2.3.4')"
```
Expected: errore `duplicate key value violates unique constraint "devices_single_active_fiscal"`.

- [ ] **Step 5: Scrivi il test del registry (fallisce)**

`Packages/EMHardwareKit/Tests/EMHardwareKitTests/HardwareRegistryTests.swift`:
```swift
import Testing
@testable import EMHardwareKit

/// Stampante finta: registra i job invece di stamparli.
actor SpyPrinter: ReceiptPrinter {
    var printed: [PrintJob] = []
    let healthy: Bool
    init(healthy: Bool = true) { self.healthy = healthy }
    func print(_ job: PrintJob) async throws { printed.append(job) }
    func checkHealth() async throws {
        if !healthy { throw HardwareError.paperOut }
    }
}

func job(_ title: String) -> PrintJob {
    PrintJob(title: title, lines: [.init(text: "riga")])
}

@Test func routesJobsToThePrinterOfTheDepartment() async throws {
    let cucina = SpyPrinter(), bar = SpyPrinter()
    let registry = HardwareRegistry()
    await registry.registerPrinter(cucina, department: "cucina")
    await registry.registerPrinter(bar, department: "bar")

    let target = try await registry.receiptPrinter(department: "bar")
    try await target.print(job("ordine bar"))

    #expect(await bar.printed.map(\.title) == ["ordine bar"])
    #expect(await cucina.printed.isEmpty)
}

@Test func missingDepartmentIsAnErrorNotASilentDrop() async {
    let registry = HardwareRegistry()
    await #expect(throws: HardwareError.self) {
        _ = try await registry.receiptPrinter(department: "pasticceria")
    }
}

@Test func healthReportsEveryDeviceIncludingTheBrokenOnes() async throws {
    let registry = HardwareRegistry()
    await registry.registerPrinter(SpyPrinter(healthy: true), department: "cucina")
    await registry.registerPrinter(SpyPrinter(healthy: false), department: "bar")

    let health = await registry.allHealth()
    #expect(health["cucina"] == .ok)
    #expect(health["bar"] != .ok)
}
```

- [ ] **Step 6: Verifica che fallisca**

Run: `cd Packages/EMHardwareKit && swift test --filter HardwareRegistryTests`
Expected: FAIL — `cannot find 'HardwareRegistry' in scope`.

- [ ] **Step 7: Implementa il registry**

`Packages/EMHardwareKit/Sources/EMHardwareKit/HardwareRegistry.swift`:
```swift
import Foundation

public enum DeviceHealth: Sendable, Equatable {
    case ok
    case failing(String)
}

/// Tiene i driver istanziati e risponde alla domanda "chi stampa questo?".
/// Non sa quali marche esistano: le riceve già costruite.
public actor HardwareRegistry {
    private var printers: [String: any ReceiptPrinter] = [:]
    private var fiscal: (any FiscalRegister)?
    private var terminal: (any PaymentTerminal)?

    public init() {}

    public func registerPrinter(_ printer: any ReceiptPrinter, department: String) {
        printers[department] = printer
    }

    public func registerFiscalRegister(_ register: any FiscalRegister) {
        fiscal = register
    }

    public func registerPaymentTerminal(_ t: any PaymentTerminal) {
        terminal = t
    }

    public func receiptPrinter(department: String) throws -> any ReceiptPrinter {
        guard let printer = printers[department] else {
            // Meglio un errore in faccia al cameriere che una comanda evaporata.
            throw HardwareError.notReachable(host: "nessuna stampante per il reparto \(department)")
        }
        return printer
    }

    public func fiscalRegister() throws -> any FiscalRegister {
        guard let fiscal else {
            throw HardwareError.notReachable(host: "nessun registratore fiscale configurato")
        }
        return fiscal
    }

    public func paymentTerminal() throws -> any PaymentTerminal {
        guard let terminal else {
            throw HardwareError.notReachable(host: "nessun POS configurato")
        }
        return terminal
    }

    /// Stato di tutte le stampanti, per il pannello admin. Non solleva: un
    /// dispositivo rotto deve comparire nell'elenco, non interrompere il giro.
    public func allHealth() async -> [String: DeviceHealth] {
        var result: [String: DeviceHealth] = [:]
        for (department, printer) in printers {
            do {
                try await printer.checkHealth()
                result[department] = .ok
            } catch let error as HardwareError {
                result[department] = .failing(error.displayMessage)
            } catch {
                result[department] = .failing(error.localizedDescription)
            }
        }
        return result
    }
}
```

- [ ] **Step 8: Verifica che passi**

Run: `cd Packages/EMHardwareKit && swift test`
Expected: PASS (6 test).

- [ ] **Step 9: Commit**

```bash
git add Packages/EMHardwareKit supabase scripts/check_db.sh
git commit -m "feat(hardware,db): anagrafica dispositivi e registry di routing

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 3: EMEpsonEPOS — costruzione dell'XML delle comande

**Files:**
- Create: `Packages/EMEpsonEPOS/Package.swift`
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EPOSPrintXML.swift`
- Create: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EPOSPrintXMLTests.swift`

**Interfaces:**
- Consumes: `PrintJob` (Task 1).
- Produces: `EPOSPrintXML.body(for:) -> String` e `EPOSPrintXML.escape(_:)`. Usati dal Task 4.

- [ ] **Step 1: Crea il package**

`Packages/EMEpsonEPOS/Package.swift`:
```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMEpsonEPOS",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMEpsonEPOS", targets: ["EMEpsonEPOS"])],
    dependencies: [.package(path: "../EMHardwareKit")],
    targets: [
        .target(name: "EMEpsonEPOS", dependencies: ["EMHardwareKit"]),
        .testTarget(name: "EMEpsonEPOSTests", dependencies: ["EMEpsonEPOS"]),
    ]
)
```

- [ ] **Step 2: Scrivi i test dell'XML (falliscono)**

`Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EPOSPrintXMLTests.swift`:
```swift
import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

@Test func wrapsContentInTheEposSoapEnvelope() {
    let xml = EPOSPrintXML.body(for: PrintJob(title: "TAVOLO 12", lines: []))
    #expect(xml.contains("<s:Envelope"))
    #expect(xml.contains("xmlns=\"http://www.epson-pos.com/schemas/2011/03/epos-print\""))
    #expect(xml.contains("</s:Envelope>"))
}

@Test func printsTitleQuantitiesAndIndentedNotes() {
    let job = PrintJob(
        title: "TAVOLO 12",
        subtitle: "Mario - 20:14",
        lines: [
            .init(text: "Margherita", quantity: 2),
            .init(text: "senza basilico", indented: true),
        ])
    let xml = EPOSPrintXML.body(for: job)
    #expect(xml.contains("TAVOLO 12"))
    #expect(xml.contains("Mario - 20:14"))
    #expect(xml.contains("2 x Margherita"))
    #expect(xml.contains("  senza basilico"))
}

@Test func escapesCharactersThatWouldBreakTheXML() {
    // Un piatto chiamato "Pane & burro <casa>" non deve rompere la comanda.
    let job = PrintJob(title: "T1", lines: [.init(text: "Pane & burro <casa>")])
    let xml = EPOSPrintXML.body(for: job)
    #expect(xml.contains("Pane &amp; burro &lt;casa&gt;"))
    #expect(!xml.contains("burro <casa>"))
}

@Test func escapesAmpersandFirstSoEntitiesAreNotDoubled() {
    #expect(EPOSPrintXML.escape("a & <b>") == "a &amp; &lt;b&gt;")
    #expect(!EPOSPrintXML.escape("a & b").contains("&amp;amp;"))
}

@Test func cutsOnlyWhenAsked() {
    let cutting = EPOSPrintXML.body(for: PrintJob(title: "T", lines: [], cutAtEnd: true))
    let notCutting = EPOSPrintXML.body(for: PrintJob(title: "T", lines: [], cutAtEnd: false))
    #expect(cutting.contains("<cut"))
    #expect(!notCutting.contains("<cut"))
}
```

- [ ] **Step 3: Verifica che falliscano**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: FAIL — `cannot find 'EPOSPrintXML' in scope`.

- [ ] **Step 4: Implementa il costruttore XML**

`Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EPOSPrintXML.swift`:
```swift
import Foundation
import EMHardwareKit

/// Rende un PrintJob nel dialetto ePOS-Print di Epson (stampanti serie TM).
/// Costruito a stringa: il documento è piccolo e piatto, e una libreria XML
/// qui sarebbe una dipendenza in più per zero vantaggio.
public enum EPOSPrintXML {
    public static func body(for job: PrintJob) -> String {
        var content = text(job.title, emphasis: .big)
        if let subtitle = job.subtitle {
            content += text(subtitle, emphasis: .small)
        }
        content += "<feed line=\"1\"/>"
        for line in job.lines {
            let prefix = line.indented ? "  " : ""
            let quantity = line.quantity.map { "\($0) x " } ?? ""
            content += text(prefix + quantity + line.text, emphasis: line.emphasis)
        }
        content += "<feed line=\"3\"/>"
        if job.cutAtEnd { content += "<cut type=\"feed\"/>" }

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
        <s:Body>
        <epos-print xmlns="http://www.epson-pos.com/schemas/2011/03/epos-print">
        \(content)
        </epos-print>
        </s:Body>
        </s:Envelope>
        """
    }

    private static func text(_ value: String, emphasis: PrintJob.Emphasis) -> String {
        let escaped = escape(value)
        switch emphasis {
        case .big:    return "<text width=\"2\" height=\"2\">\(escaped)&#10;</text>"
        case .small:  return "<text>\(escaped)&#10;</text>"
        case .normal: return "<text>\(escaped)&#10;</text>"
        }
    }

    /// L'ordine conta: la & va sostituita per prima, altrimenti si ri-escapa
    /// il punto e virgola delle entità appena inserite.
    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
```

- [ ] **Step 5: Verifica che passino**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: PASS (5 test).

- [ ] **Step 6: Commit**

```bash
git add Packages/EMEpsonEPOS
git commit -m "feat(epson): costruzione XML ePOS-Print per le comande

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 4: EMEpsonEPOS — trasporto HTTP e conformità ReceiptPrinter

**Files:**
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EPOSResponse.swift`
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonReceiptPrinter.swift`
- Create: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/FakeEpsonServer.swift`
- Create: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonReceiptPrinterTests.swift`

**Interfaces:**
- Consumes: `EPOSPrintXML` (Task 3), `ReceiptPrinter`/`HardwareError` (Task 1).
- Produces: `EPOSResponse.check(_:)`; `EpsonReceiptPrinter(host:timeout:)` conforme a `ReceiptPrinter`. `FakeEpsonServer` resta nei test ed è riusato dal Task 5.

- [ ] **Step 1: Scrivi i test del parser (falliscono)**

`Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonReceiptPrinterTests.swift`:
```swift
import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

@Test func readsSuccessfulResponse() throws {
    try EPOSResponse.check(#"<response success="true" code="" status="252"/>"#)
}

@Test func mapsPaperOutToATypedError() {
    #expect(throws: HardwareError.paperOut) {
        try EPOSResponse.check(#"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    }
}

@Test func mapsCoverOpenToATypedError() {
    #expect(throws: HardwareError.coverOpen) {
        try EPOSResponse.check(#"<response success="false" code="EPTR_COVER_OPEN" status="4"/>"#)
    }
}

@Test func unknownFailureKeepsTheCodeVisible() {
    #expect(throws: HardwareError.self) {
        try EPOSResponse.check(#"<response success="false" code="SchemaError" status="0"/>"#)
    }
}

@Test func garbageResponseIsReportedNotSwallowed() {
    #expect(throws: HardwareError.self) { try EPOSResponse.check("non e' xml") }
}
```

- [ ] **Step 2: Verifica che falliscano**

Run: `cd Packages/EMEpsonEPOS && swift test --filter EpsonReceiptPrinterTests`
Expected: FAIL — `cannot find 'EPOSResponse' in scope`.

- [ ] **Step 3: Implementa il parser**

`Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EPOSResponse.swift`:
```swift
import Foundation
import EMHardwareKit

/// Legge la risposta di una stampante Epson e la traduce in un errore tipizzato.
/// La risposta è un singolo elemento `<response success=… code=… status=…/>`.
public enum EPOSResponse {
    public static func check(_ xml: String) throws {
        guard let success = attribute("success", in: xml) else {
            throw HardwareError.malformedResponse(String(xml.prefix(200)))
        }
        guard success != "true" else { return }

        let code = attribute("code", in: xml) ?? ""
        switch code {
        case "EPTR_REC_EMPTY": throw HardwareError.paperOut
        case "EPTR_COVER_OPEN": throw HardwareError.coverOpen
        case "DeviceNotFound", "EPTR_AUTOMATICAL": throw HardwareError.deviceBusy
        default:
            throw HardwareError.rejected(code: code.isEmpty ? "sconosciuto" : code,
                                         message: "il dispositivo ha rifiutato il documento")
        }
    }

    /// Estrattore minimo: il documento è un tag solo, XMLParser sarebbe sovrappeso.
    static func attribute(_ name: String, in xml: String) -> String? {
        guard let range = xml.range(of: "\(name)=\"") else { return nil }
        let rest = xml[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
```

- [ ] **Step 4: Verifica il parser**

Run: `cd Packages/EMEpsonEPOS && swift test --filter EpsonReceiptPrinterTests`
Expected: PASS (5 test).

- [ ] **Step 5: Scrivi il finto server e i test di trasporto (falliscono)**

`Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/FakeEpsonServer.swift`:
```swift
import Foundation
import Network

/// Finta stampante Epson: un server HTTP minimo che risponde ciò che gli si dice
/// e conserva l'ultimo corpo ricevuto. Prova il driver senza hardware.
final class FakeEpsonServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-epson")
    private let lock = NSLock()
    private var _lastBody = ""
    private let responseXML: String

    var lastBody: String { lock.lock(); defer { lock.unlock() }; return _lastBody }
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init(responding responseXML: String) throws {
        self.responseXML = responseXML
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params, on: .any)
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.start(queue: queue)
        var waited = 0
        while listener.port == nil && waited < 300 {
            usleep(10_000); waited += 1
        }
    }

    func stop() { listener.cancel() }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            if let data, let request = String(data: data, encoding: .utf8),
               let bodyStart = request.range(of: "\r\n\r\n") {
                self.lock.lock()
                self._lastBody = String(request[bodyStart.upperBound...])
                self.lock.unlock()
            }
            let response = "HTTP/1.1 200 OK\r\n"
                + "Content-Type: text/xml\r\n"
                + "Content-Length: \(self.responseXML.utf8.count)\r\n"
                + "Connection: close\r\n\r\n"
                + self.responseXML
            conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }
}
```

Aggiungi a `EpsonReceiptPrinterTests.swift`:
```swift
@Test func sendsTheJobAndAcceptsSuccess() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="252"/>"#)
    defer { server.stop() }

    let printer = EpsonReceiptPrinter(host: "127.0.0.1:\(server.port)")
    try await printer.print(PrintJob(title: "TAVOLO 7", lines: [.init(text: "Diavola", quantity: 1)]))

    #expect(server.lastBody.contains("TAVOLO 7"))
    #expect(server.lastBody.contains("1 x Diavola"))
}

@Test func surfacesPaperOutFromTheDevice() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    defer { server.stop() }

    let printer = EpsonReceiptPrinter(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.paperOut) {
        try await printer.print(PrintJob(title: "T", lines: []))
    }
}

@Test func unreachableHostIsAnError() async throws {
    // Porta 9 (discard): nessuno risponde HTTP.
    let printer = EpsonReceiptPrinter(host: "127.0.0.1:9", timeout: 2)
    await #expect(throws: HardwareError.self) {
        try await printer.print(PrintJob(title: "T", lines: []))
    }
}
```

- [ ] **Step 6: Verifica che falliscano**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: FAIL — `cannot find 'EpsonReceiptPrinter' in scope`.

- [ ] **Step 7: Implementa il driver**

`Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonReceiptPrinter.swift`:
```swift
import Foundation
import EMHardwareKit

/// Stampante termica Epson serie TM, pilotata via ePOS-Print su HTTP.
/// `host` è "ip" oppure "ip:porta" (la porta serve ai test).
public struct EpsonReceiptPrinter: ReceiptPrinter {
    let host: String
    let timeout: TimeInterval

    public init(host: String, timeout: TimeInterval = 10) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL {
        URL(string: "http://\(host)/cgi-bin/epos/service.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")!
    }

    public func print(_ job: PrintJob) async throws {
        try await send(EPOSPrintXML.body(for: job))
    }

    /// Documento vuoto senza taglio: la stampante risponde senza consumare carta.
    public func checkHealth() async throws {
        try await send(EPOSPrintXML.body(for: PrintJob(title: "", lines: [], cutAtEnd: false)))
    }

    private func send(_ xml: String) async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\"", forHTTPHeaderField: "SOAPAction")
        request.httpBody = Data(xml.utf8)

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw HardwareError.notReachable(host: host)
        }
        guard let body = String(data: data, encoding: .utf8) else {
            throw HardwareError.malformedResponse("risposta non testuale")
        }
        try EPOSResponse.check(body)
    }
}
```

- [ ] **Step 8: Verifica che passino**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: PASS (13 test).

- [ ] **Step 9: Commit**

```bash
git add Packages/EMEpsonEPOS
git commit -m "feat(epson): driver ReceiptPrinter su HTTP con finto server nei test

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 5: EMEpsonEPOS — registratore telematico (Fiscal ePOS-Print)

**Files:**
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/FiscalXML.swift`
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonFiscalRegister.swift`
- Create: `Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonFiscalRegisterTests.swift`

**Interfaces:**
- Consumes: `FiscalReceipt`, `FiscalOutcome`, `FiscalRegister`, `Money` (Task 1); `FakeEpsonServer`, `EPOSResponse` (Task 4).
- Produces: `FiscalXML.receipt(_:operatorID:)`, `FiscalXML.zReport(operatorID:)`, `EpsonFiscalRegister(host:timeout:)`. È ciò che il Piano 5 (cassa) userà per battere lo scontrino.

- [ ] **Step 1: Scrivi i test (falliscono)**

`Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests/EpsonFiscalRegisterTests.swift`:
```swift
import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

func sampleReceipt() -> FiscalReceipt {
    FiscalReceipt(
        lines: [
            .init(description: "Margherita", quantity: 2, unitPrice: Money(cents: 800), department: 1),
            .init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 2),
        ],
        payments: [.init(method: .contanti, amount: Money(cents: 1720))])
}

@Test func buildsAFiscalReceiptWithOneRowPerLine() {
    let xml = FiscalXML.receipt(sampleReceipt())
    #expect(xml.contains("<beginFiscalReceipt"))
    #expect(xml.contains("<endFiscalReceipt"))
    #expect(xml.contains("description=\"Margherita\""))
    #expect(xml.contains("quantity=\"2\""))
    // Prezzo unitario col punto, non con la virgola.
    #expect(xml.contains("unitPrice=\"8.00\""))
    #expect(xml.contains("department=\"1\""))
}

@Test func mapsPaymentMethodsToEpsonCodes() {
    #expect(FiscalXML.receipt(sampleReceipt()).contains("paymentType=\"0\""))

    let carta = FiscalReceipt(
        lines: [.init(description: "X", quantity: 1, unitPrice: Money(cents: 100), department: 1)],
        payments: [.init(method: .elettronico, amount: Money(cents: 100))])
    #expect(FiscalXML.receipt(carta).contains("paymentType=\"2\""))
}

@Test func escapesDescriptionsSoAQuoteCannotBreakTheDocument() {
    let receipt = FiscalReceipt(
        lines: [.init(description: "Vino \"della casa\" & co", quantity: 1,
                      unitPrice: Money(cents: 500), department: 1)],
        payments: [.init(method: .contanti, amount: Money(cents: 500))])
    let xml = FiscalXML.receipt(receipt)
    #expect(xml.contains("&quot;della casa&quot;"))
    #expect(xml.contains("&amp; co"))
}

@Test func readsTheDocumentNumberFromTheResponse() async throws {
    let response = """
    <response success="true" code="" status="0">
    <addInfo><fiscalReceiptNumber>0042</fiscalReceiptNumber>
    <fiscalReceiptDate>20/07/2026</fiscalReceiptDate></addInfo></response>
    """
    let server = try FakeEpsonServer(responding: response)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    let outcome = try await rt.receipt(sampleReceipt())

    #expect(outcome.documentNumber == "0042")
    #expect(server.lastBody.contains("printRecItem"))
}

@Test func missingDocumentNumberIsAnErrorNotAFakeSuccess() async throws {
    // Senza numero di documento l'incasso non e' tracciabile: non si puo'
    // far finta che lo scontrino sia andato bene.
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.self) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func refusesToPretendAReceiptSucceededWhenTheDeviceSaysNo() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.paperOut) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func dailyCloseSendsAZReport() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    try await rt.dailyClose()
    #expect(server.lastBody.contains("printZReport"))
}
```

- [ ] **Step 2: Verifica che falliscano**

Run: `cd Packages/EMEpsonEPOS && swift test --filter EpsonFiscalRegisterTests`
Expected: FAIL — `cannot find 'FiscalXML' in scope`.

- [ ] **Step 3: Implementa la costruzione dell'XML fiscale**

`Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/FiscalXML.swift`:
```swift
import Foundation
import EMHardwareKit

/// Dialetto Fiscal ePOS-Print delle stampanti telematiche Epson (serie FP).
/// Struttura: apertura, una riga per prodotto, i pagamenti, chiusura.
public enum FiscalXML {
    /// Codici pagamento della RT: 0 contanti, 2 elettronico, 3 non riscosso.
    static func paymentCode(_ method: PaymentMethod) -> Int {
        switch method {
        case .contanti: 0
        case .elettronico: 2
        case .nonRiscosso: 3
        }
    }

    static func label(_ method: PaymentMethod) -> String {
        switch method {
        case .contanti: "Contante"
        case .elettronico: "Elettronico"
        case .nonRiscosso: "Non riscosso"
        }
    }

    public static func receipt(_ receipt: FiscalReceipt, operatorID: String = "1") -> String {
        var rows = "<beginFiscalReceipt operator=\"\(operatorID)\" />"
        for line in receipt.lines {
            rows += "<printRecItem operator=\"\(operatorID)\""
                + " description=\"\(escape(line.description))\""
                + " quantity=\"\(line.quantity)\""
                + " unitPrice=\"\(line.unitPrice.xmlValue)\""
                + " department=\"\(line.department)\" justification=\"1\" />"
        }
        for payment in receipt.payments {
            rows += "<printRecTotal operator=\"\(operatorID)\""
                + " description=\"\(escape(label(payment.method)))\""
                + " payment=\"\(payment.amount.xmlValue)\""
                + " paymentType=\"\(paymentCode(payment.method))\""
                + " index=\"0\" justification=\"1\" />"
        }
        rows += "<endFiscalReceipt operator=\"\(operatorID)\" />"

        return """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReceipt>
        \(rows)
        </printerFiscalReceipt>
        </Service>
        """
    }

    public static func zReport(operatorID: String = "1") -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <Service>
        <printerFiscalReport>
        <printZReport operator="\(operatorID)" />
        </printerFiscalReport>
        </Service>
        """
    }

    /// Le descrizioni finiscono dentro attributi XML: virgolette e & vanno neutralizzate.
    static func escape(_ s: String) -> String { EPOSPrintXML.escape(s) }
}
```

- [ ] **Step 4: Implementa il driver fiscale**

`Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonFiscalRegister.swift`:
```swift
import Foundation
import EMHardwareKit

/// Registratore telematico Epson (FP-81 II RT e simili) via Fiscal ePOS-Print.
public struct EpsonFiscalRegister: FiscalRegister {
    let host: String
    let timeout: TimeInterval

    public init(host: String, timeout: TimeInterval = 15) {
        self.host = host
        self.timeout = timeout
    }

    var endpoint: URL {
        URL(string: "http://\(host)/cgi-bin/fpmate.cgi?devid=local_printer&timeout=\(Int(timeout * 1000))")!
    }

    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        let body = try await send(FiscalXML.receipt(receipt))
        // Senza numero di documento l'incasso non e' tracciabile: meglio un
        // errore in cassa che uno scontrino fantasma dato per buono.
        guard let number = element("fiscalReceiptNumber", in: body) else {
            throw HardwareError.malformedResponse("manca fiscalReceiptNumber")
        }
        return FiscalOutcome(documentNumber: number, zNumber: element("zRepNumber", in: body))
    }

    public func dailyClose() async throws {
        _ = try await send(FiscalXML.zReport())
    }

    public func checkHealth() async throws {
        _ = try await send("""
        <?xml version="1.0" encoding="utf-8"?>
        <Service><printerFiscalReceipt><displayText operator="1" data="" /></printerFiscalReceipt></Service>
        """)
    }

    @discardableResult
    private func send(_ xml: String) async throws -> String {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(xml.utf8)

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw HardwareError.notReachable(host: host)
        }
        guard let body = String(data: data, encoding: .utf8) else {
            throw HardwareError.malformedResponse("risposta non testuale")
        }
        try EPOSResponse.check(body)
        return body
    }

    private func element(_ name: String, in xml: String) -> String? {
        guard let open = xml.range(of: "<\(name)>"),
              let close = xml.range(of: "</\(name)>", range: open.upperBound..<xml.endIndex)
        else { return nil }
        return String(xml[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
```

- [ ] **Step 5: Verifica che passino**

Run: `cd Packages/EMEpsonEPOS && swift test`
Expected: PASS (20 test).

- [ ] **Step 6: Commit**

```bash
git add Packages/EMEpsonEPOS
git commit -m "feat(epson): driver del registratore telematico (Fiscal ePOS-Print)

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

### Task 6: Pannello admin — dispositivi, stato e stampa di prova

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/DeviceRepository.swift`
- Create: `Packages/EMCore/Tests/EMCoreTests/DeviceRepositoryIntegrationTests.swift`
- Create: `App/HardwareComposer.swift`
- Create: `App/HardwareAdminView.swift`
- Modify: `App/RootView.swift` (la home admin apre il pannello)
- Modify: `project.yml` (aggiungi i due package al target)

**Interfaces:**
- Consumes: `HardwareRegistry`, `PrintJob`, `HardwareError`, `DeviceHealth`, i driver Epson, `EMButton`.
- Produces: `DeviceRow` + `DeviceRepository.devices()`; `HardwareComposer.buildRegistry(from:)` — **l'unico posto dell'app che conosce i nomi dei driver**; `HardwareAdminView`.

- [ ] **Step 1: Collega i package al progetto**

In `project.yml`, sotto `packages:` aggiungi:
```yaml
  EMHardwareKit:
    path: Packages/EMHardwareKit
  EMEpsonEPOS:
    path: Packages/EMEpsonEPOS
```
e sotto le `dependencies:` del target `EasyManager`:
```yaml
      - package: EMHardwareKit
      - package: EMEpsonEPOS
```

- [ ] **Step 2: Scrivi il test del repository (fallisce)**

`Packages/EMCore/Tests/EMCoreTests/DeviceRepositoryIntegrationTests.swift`:
```swift
import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled))
struct DeviceRepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsSeededDevices() async throws {
        let repo = DeviceRepository(client: try await loggedClient())
        let devices = try await repo.devices()
        #expect(devices.count == 4)
        #expect(devices.contains { $0.department == "cucina" && $0.driver == "epson_epos" })
        #expect(devices.filter { $0.kind == "fiscal_register" }.count == 1)
    }

    @Test func onlyActiveDevicesAreReturned() async throws {
        let repo = DeviceRepository(client: try await loggedClient())
        #expect(try await repo.devices().allSatisfy(\.active))
    }
}
```

- [ ] **Step 3: Verifica che fallisca**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter DeviceRepositoryIntegrationTests`
Expected: FAIL — `cannot find 'DeviceRepository' in scope`.

- [ ] **Step 4: Implementa il repository**

`Packages/EMCore/Sources/EMCore/DeviceRepository.swift`:
```swift
import Foundation
import Supabase

/// Riga della tabella `devices`. Sta in EMCore e non in EMHardwareKit:
/// quel package non deve sapere che esiste un database.
public struct DeviceRow: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let kind: String
    public let driver: String
    public let host: String
    public let department: String?
    public let active: Bool
}

public struct DeviceRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func devices() async throws -> [DeviceRow] {
        try await client.from("devices").select()
            .eq("active", value: true)
            .order("name").execute().value
    }
}
```

- [ ] **Step 5: Verifica che passi**

Run: `cd Packages/EMCore && EM_IT=1 swift test --filter DeviceRepositoryIntegrationTests`
Expected: PASS (2 test).

- [ ] **Step 6: Scrivi il compositore dei driver**

`App/HardwareComposer.swift`:
```swift
import EMCore
import EMEpsonEPOS
import EMHardwareKit

/// Traduce le righe di `devices` in driver concreti. È l'unico punto dell'app
/// che conosce i nomi dei driver: aggiungere una marca significa aggiungere un
/// package e un `case` qui.
enum HardwareComposer {
    static func buildRegistry(from rows: [DeviceRow]) async -> HardwareRegistry {
        let registry = HardwareRegistry()
        for row in rows {
            switch (row.kind, row.driver) {
            case ("receipt_printer", "epson_epos"):
                if let department = row.department {
                    await registry.registerPrinter(EpsonReceiptPrinter(host: row.host),
                                                   department: department)
                }
            case ("fiscal_register", "epson_fiscal"):
                await registry.registerFiscalRegister(EpsonFiscalRegister(host: row.host))
            default:
                continue  // driver sconosciuto: resta non configurato, non si finge
            }
        }
        return registry
    }
}
```

- [ ] **Step 7: Scrivi il pannello admin**

`App/HardwareAdminView.swift`:
```swift
import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

struct HardwareAdminView: View {
    let client: SupabaseClient

    @State private var rows: [DeviceRow] = []
    @State private var health: [String: DeviceHealth] = [:]
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        List {
            Section("Dispositivi") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.name).font(.headline)
                        Text("\(row.driver) · \(row.host)" + (row.department.map { " · \($0)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                        if let department = row.department, let state = health[department] {
                            switch state {
                            case .ok:
                                Label("Raggiungibile", systemImage: "checkmark.circle")
                                    .font(.caption).foregroundStyle(.green)
                            case .failing(let why):
                                Label(why, systemImage: "exclamationmark.triangle")
                                    .font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }
            }
            Section {
                EMButton(busy ? "Attendere…" : "Verifica stato") {
                    Task { await refreshHealth() }
                }.disabled(busy)

                ForEach(rows.filter { $0.kind == "receipt_printer" }) { row in
                    if let department = row.department {
                        EMButton("Stampa di prova — \(row.name)") {
                            Task { await testPrint(department: department, name: row.name) }
                        }.disabled(busy)
                    }
                }
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("Hardware")
        .task { rows = (try? await DeviceRepository(client: client).devices()) ?? [] }
    }

    private func refreshHealth() async {
        busy = true; defer { busy = false }
        health = await HardwareComposer.buildRegistry(from: rows).allHealth()
    }

    private func testPrint(department: String, name: String) async {
        busy = true; defer { busy = false }
        do {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            let printer = try await registry.receiptPrinter(department: department)
            try await printer.print(PrintJob(
                title: "PROVA DI STAMPA",
                subtitle: name,
                lines: [.init(text: "Se leggi questo, la stampante e' collegata.")]))
            message = "Stampa inviata a \(name)."
        } catch let error as HardwareError {
            message = error.displayMessage
        } catch {
            message = error.localizedDescription
        }
    }
}
```

- [ ] **Step 8: Collega il pannello alla home admin**

In `App/RootView.swift`, dentro `roleHome(station:staff:)`, sotto i `Text` esistenti:
```swift
                if station.role == .admin {
                    NavigationLink("Hardware") {
                        HardwareAdminView(client: model.client)
                    }
                }
```

- [ ] **Step 9: Verifica tutto**

Run:
```bash
cd /Users/zens/easymanager
xcodegen generate
EM_IT=1 ./scripts/verify.sh
```
Expected: `VERIFY OK`. L'output deve nominare tutti e quattro i package (`EMCore`, `EMDesignSystem`, `EMHardwareKit`, `EMEpsonEPOS`): `verify.sh` cicla su `Packages/*/`, quindi dovrebbero entrare da soli — se non compaiono, correggi lo script.

Poi la prova manuale sul simulatore (`iPad Pro 11-inch (M4)`): entra come `admin@dev.local` / `dev-password`, PIN `9999`, apri "Hardware". Devono comparire i 4 dispositivi seminati; "Verifica stato" deve mostrarli **in rosso come non raggiungibili** (gli IP del seed non esistono) — è il risultato atteso, e dimostra che l'errore arriva in faccia all'utente invece di sparire. Una "Stampa di prova" deve mostrare lo stesso messaggio di errore, non restare muta.

- [ ] **Step 10: Commit**

```bash
git add App Packages/EMCore project.yml
git commit -m "feat(app): pannello hardware con stato dispositivi e stampa di prova

Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>"
```

---

## Note per chi esegue

- **L'XML Epson va confermato sul dispositivo vero.** I due dialetti qui sopra sono quelli documentati da Epson (`service.cgi` per ePOS-Print, `fpmate.cgi` per Fiscal ePOS-Print), ma i codici di pagamento, i reparti fiscali e i campi restituiti variano con firmware e configurazione della RT. I test contro il finto server provano che il driver costruisce e interpreta ciò che *crediamo* corretto; la prima stampa su hardware reale resta un passaggio obbligato prima della produzione.
- **I reparti fiscali non sono i reparti di produzione.** Sulla RT `department` è lo scaglione IVA configurato nel dispositivo; nel menù `menu_items.department` è cucina/pizzeria/bar. Il Piano 5 dovrà mappare l'aliquota IVA del piatto sul reparto fiscale giusto: non confonderli.
- `BarcodeSource` resta un protocollo senza implementazioni: la camera via VisionKit arriva nel Piano 6, dove il magazzino la usa davvero. Stessa cosa per `PaymentTerminal`, il cui primo driver ("POS manuale") arriva nel Piano 5 con la cassa.
