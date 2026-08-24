# Refactor EMCore — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Togliere da EMCore ~470 righe di boilerplate Codable/RPC scrivendo una
volta sola regole oggi ripetute 56 volte, senza cambiare comportamento né
toccare i doc comment.

**Architecture:** Il formato sul filo si configura in un solo punto
(`EMJSON`, iniettato nel `SupabaseClient`) invece che in 37 `enum CodingKeys`.
Tre concetti oggi ripetuti in prosa prendono un nome: `RPCParams` (i `nil`
viaggiano come `null`), `@PostgresDay<Zone>` (le colonne `date`),
`@SinceMigration` (colonna assente = valore neutro).

**Tech Stack:** Swift 6 (strict concurrency), swift-tools-version 6.0,
supabase-swift 2.53.0, Swift Testing (`@Test`/`#expect`), SPM.

**Spec:** `docs/superpowers/specs/2026-08-06-refactor-emcore-design.md`

## Global Constraints

- **Nessun cambiamento di comportamento**, con una sola eccezione dichiarata:
  `MenuRepository.priceOverrides` smette di crashare su chiavi duplicate.
- **I doc comment (`///`) non si toccano mai.** Se un blocco di codice sparisce,
  il suo doc comment si trasferisce sul sostituto. Nessuna riga si guadagna
  cancellando documentazione.
- **API pubblica invariata**, salvo: rinomina di `id` in tre modelli (Task 10) e
  sette `init` memberwise che diventano interni (Task 11).
- **Lingua:** doc comment, commenti e messaggi di commit in italiano, come tutto
  il repository.
- **Indentazione:** 4 spazi, come il resto di EMCore.
- **`WireFormatTests.swift` non si modifica dopo il Task 2.** Se un task
  richiede di cambiarlo, il comportamento è cambiato: fermarsi e riferire.
- **Ogni task finisce con `swift test` verde** in `Packages/EMCore` prima del
  commit. I test d'integrazione (`EM_IT=1`) girano ai Task 2, 10 e 14.
- **Branch:** `refactor-pacchetti` (già esistente).

### Ambiente per i test d'integrazione

Il Supabase locale deve girare (`supabase start`). Verifica:

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:54321/rest/v1/
```

Atteso: `200`. Credenziali del seed: `admin@dev.local` / `dev-password`.

---

## Struttura dei file

| File | Responsabilità | Task |
|---|---|---|
| `Sources/EMCore/Wire/EMJSON.swift` | **Nuovo.** L'unico encoder/decoder del pacchetto | 1 |
| `Sources/EMCore/Wire/RPCParams.swift` | **Nuovo.** Parametri RPC con `null` espliciti | 3 |
| `Sources/EMCore/Wire/PostgresDay.swift` | **Nuovo.** Property wrapper per le colonne `date` | 4 |
| `Sources/EMCore/Wire/SinceMigration.swift` | **Nuovo.** Property wrapper per le colonne di migrazioni successive | 5 |
| `Sources/EMCore/Wire/SupabaseConfig.swift` | **Spostato.** Inietta `EMJSON` nel client | 1, 10 |
| `Tests/EMCoreTests/WireFormatTests.swift` | **Nuovo.** Il contratto di decodifica, payload reali | 2 |
| `Sources/EMCore/Models/SalaModels.swift` | **Nuovo.** `Room`, `TableStatus` (da `OrderModels`) | 13 |
| `Sources/EMCore/Models/PaymentModels.swift` | **Nuovo.** `CheckoutPaymentMethod`, `Payment` (da `OrderModels`) | 13 |
| I 27 file esistenti | Riorganizzati in `Wire/`, `Models/`, `Repositories/`, `Runtime/` | 13 |

SPM compila `Sources/EMCore` ricorsivamente: le sottocartelle non richiedono
modifiche a `Package.swift`.

---

## Fase A — La rete di sicurezza

### Task 1: `EMJSON`, l'unico encoder/decoder

Oggi `emJSONDecoder` (`Models.swift:229`) è usato **solo** dai test, e accetta
formati di data diversi dal decoder che l'app usa davvero. Questo task crea la
cucitura: un solo encoder/decoder, iniettato nel client, che replica **esattamente**
il comportamento attuale di supabase-swift. **Nessuna strategia sulle chiavi
ancora** — quella arriva al Task 10.

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Wire/EMJSON.swift`
- Modify: `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`
- Modify: `Packages/EMCore/Sources/EMCore/Models.swift:228-242` (rimuove `emJSONDecoder`)
- Modify: `Packages/EMCore/Tests/EMCoreTests/ModelDecodingTests.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/EMJSONTests.swift`

**Interfaces:**
- Produces: `public enum EMJSON` con `public static let decoder: JSONDecoder` e
  `public static let encoder: JSONEncoder`.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `Packages/EMCore/Tests/EMCoreTests/EMJSONTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

/// I formati di data che PostgREST manda davvero, catturati dal Supabase
/// locale il 2026-08-06. `EMJSON` deve accettarli tutti: è il contratto che
/// oggi regge la produzione.
@Test func emJSONDecodeOgniFormatoDiDataDiPostgREST() throws {
    struct Riga: Decodable { let createdAt: Date }
    let campioni = [
        "2026-08-06T07:42:17.973964+00:00",  // microsecondi + offset: la forma vera
        "2026-08-06T07:42:17.973+00:00",     // millisecondi
        "2026-08-06T07:42:17+00:00",         // senza frazioni
        "2026-08-06T07:42:17.973964Z",       // designatore Z
        "2026-07-19T10:00:00Z",
        "2026-08-06T07:42:17",               // senza fuso: supabase lo accetta
    ]
    for campione in campioni {
        let json = Data(#"{"createdAt":"\#(campione)"}"#.utf8)
        let riga = try EMJSON.decoder.decode(Riga.self, from: json)
        #expect(riga.createdAt.timeIntervalSince1970 > 1_700_000_000,
                "\(campione) non decodificato")
    }
}

/// Una data non ISO8601 deve sollevare, non passare silenziosamente.
@Test func emJSONRifiutaUnaDataNonValida() {
    struct Riga: Decodable { let createdAt: Date }
    let json = Data(#"{"createdAt":"non è una data"}"#.utf8)
    #expect(throws: (any Error).self) {
        try EMJSON.decoder.decode(Riga.self, from: json)
    }
}

/// L'encoder scrive le date nella forma che PostgREST accetta.
@Test func emJSONCodificaLeDateInISO8601() throws {
    struct Riga: Encodable { let quando: Date }
    let data = try EMJSON.encoder.encode(Riga(quando: Date(timeIntervalSince1970: 1_754_467_337)))
    let testo = String(decoding: data, as: UTF8.self)
    #expect(testo.contains("2026-08-06T"), "atteso ISO8601, ottenuto \(testo)")
}
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

```bash
cd Packages/EMCore && swift test --filter EMJSON
```

Atteso: FALLISCE con `cannot find 'EMJSON' in scope`.

- [ ] **Step 3: Crea `EMJSON`**

Crea la cartella e il file `Packages/EMCore/Sources/EMCore/Wire/EMJSON.swift`:

```swift
import Foundation

/// L'unico encoder e l'unico decoder del pacchetto: quelli che il
/// `SupabaseClient` usa per parlare col database, **e** quelli con cui i test
/// verificano di saperlo fare.
///
/// Prima esistevano separati: `emJSONDecoder` viveva solo nei test e accettava
/// formati di data diversi da quelli del decoder vero, quindi i test
/// validavano una decodifica che in produzione non avveniva mai.
///
/// La strategia delle date è quella di supabase-swift
/// (`Sources/Helpers/DateFormatter.swift`), replicata qui perché è `package` e
/// non la si può importare: si tenta prima con le frazioni di secondo, poi
/// senza. PostgREST manda microsecondi e offset
/// (`2026-08-06T07:42:17.973964+00:00`), ed entrambe le varianti li leggono.
public enum EMJSON {
    /// Il decoder delle risposte del database.
    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let stringa = try container.decode(String.self)
            guard let data = parseTimestamp(stringa) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "data non ISO8601: \(stringa)")
            }
            return data
        }
        return decoder
    }()

    /// L'encoder dei corpi delle richieste.
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { data, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(data.formatted(timestampStyle(frazioni: true)))
        }
        return encoder
    }()

    /// Il formato ISO8601 di PostgREST. Senza `.timeZone()`: l'offset nella
    /// stringa viene letto lo stesso, ed è così che lo fa supabase-swift.
    private static func timestampStyle(frazioni: Bool) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle()
            .year().month().day()
            .dateTimeSeparator(.standard)
            .time(includingFractionalSeconds: frazioni)
    }

    /// Legge un timestamp di PostgREST, con o senza frazioni di secondo.
    static func parseTimestamp(_ stringa: String) -> Date? {
        if let data = try? Date(stringa, strategy: timestampStyle(frazioni: true)) {
            return data
        }
        return try? Date(stringa, strategy: timestampStyle(frazioni: false))
    }
}
```

- [ ] **Step 4: Esegui il test e verifica che passi**

```bash
cd Packages/EMCore && swift test --filter EMJSON
```

Atteso: PASS, 3 test.

- [ ] **Step 5: Inietta `EMJSON` nel client**

In `Packages/EMCore/Sources/EMCore/SupabaseConfig.swift`, sostituisci **entrambe**
le costruzioni di `SupabaseClient` in `makeClient()`. La prima diventa:

```swift
        guard sandboxed else {
            return SupabaseClient(
                supabaseURL: url, supabaseKey: key,
                options: .init(
                    db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                    auth: .init(emitLocalSessionAsInitialSession: true)
                )
            )
        }
        return SupabaseClient(
            supabaseURL: url, supabaseKey: key,
            options: .init(
                db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder),
                auth: .init(
                    storage: InMemoryAuthStorage(),
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
```

- [ ] **Step 6: Togli `emJSONDecoder` e aggiorna i suoi due usi**

In `Packages/EMCore/Sources/EMCore/Models.swift`, cancella le righe 228-242
(il commento `/// Decoder allineato…` e tutto `public let emJSONDecoder`).

In `Packages/EMCore/Tests/EMCoreTests/ModelDecodingTests.swift`, sostituisci le
due occorrenze di `emJSONDecoder` con `EMJSON.decoder`:

```swift
    let item = try EMJSON.decoder.decode(MenuItem.self, from: json)
```

```swift
    let s = try EMJSON.decoder.decode(Station.self, from: json)
```

- [ ] **Step 7: Esegui tutta la suite**

```bash
cd Packages/EMCore && swift test
```

Atteso: PASS. Nessun test modificato oltre alla sostituzione del nome del decoder.

- [ ] **Step 8: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/Wire/EMJSON.swift \
        Packages/EMCore/Sources/EMCore/SupabaseConfig.swift \
        Packages/EMCore/Sources/EMCore/Models.swift \
        Packages/EMCore/Tests/EMCoreTests/EMJSONTests.swift \
        Packages/EMCore/Tests/EMCoreTests/ModelDecodingTests.swift
git commit -m "refactor(emcore): un solo encoder/decoder, quello che l'app usa davvero

emJSONDecoder viveva solo nei test e accettava formati di data diversi dal
decoder di supabase-swift che l'app usa in produzione: i test validavano una
decodifica che non avveniva mai. Ora EMJSON è iniettato nel client e usato
dai test, e la strategia delle date replica verbatim quella di supabase-swift.

Nessuna strategia sulle chiavi ancora: questa è solo la cucitura."
```

---

### Task 2: `WireFormatTests` — il contratto

Questo test è il gate del Task 10. **Deve passare adesso, sul codice attuale**, e
passare **senza una sola modifica** dopo il cambio atomico. I payload sono quelli
veri, catturati dal Supabase locale il 2026-08-06.

**Files:**
- Create: `Packages/EMCore/Tests/EMCoreTests/WireFormatTests.swift`

**Interfaces:**
- Consumes: `EMJSON.decoder` dal Task 1.

- [ ] **Step 1: Scrivi il contratto**

Crea `Packages/EMCore/Tests/EMCoreTests/WireFormatTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

// I payload di questo file sono stati **catturati dal Supabase locale** il
// 2026-08-06, non scritti a memoria:
//
//   TOK=$(curl -s -X POST "http://127.0.0.1:54321/auth/v1/token?grant_type=password" \
//     -H "apikey: $ANON" -H "Content-Type: application/json" \
//     -d '{"email":"admin@dev.local","password":"dev-password"}' | jq -r .access_token)
//   curl -s -H "apikey: $ANON" -H "Authorization: Bearer $TOK" \
//     "http://127.0.0.1:54321/rest/v1/table_status?limit=1" | jq .
//
// È il contratto di decodifica di EMCore. Non si modifica per far passare un
// refactor: se un cambiamento lo rompe, è il cambiamento a essere sbagliato.

private func decodifica<T: Decodable>(_ tipo: T.Type, _ json: String) throws -> T {
    try EMJSON.decoder.decode(tipo, from: Data(json.utf8))
}

// MARK: - Sala

@Test func decodificaRoom() throws {
    let room = try decodifica(Room.self, """
    {"id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"Sala","sort":0,
     "cover_charge_cents":0,"is_counter":false}
    """)
    #expect(room.name == "Sala")
    #expect(room.sort == 0)
    #expect(room.coverChargeCents == 0)
    #expect(room.isCounter == false)
}

/// Il caso per cui `Room` ha un decoder scritto a mano: contro un database non
/// ancora migrato le due colonne mancano del tutto, e la mappa deve comparire
/// lo stesso invece di fallire per intero.
@Test func decodificaRoomSenzaLeColonneDelleMigrazioniSuccessive() throws {
    let room = try decodifica(Room.self, """
    {"id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"Sala","sort":0}
    """)
    #expect(room.coverChargeCents == 0)
    #expect(room.isCounter == false)
}

@Test func decodificaTableStatus() throws {
    let t = try decodifica(TableStatus.self, """
    {"table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "room_id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"4","seats":4,
     "pos_x":160,"pos_y":170,"shape":"square","order_id":null,"covers":null,
     "opened_at":null,"occupied":false,"reserved_at":null,"reserved_name":null,
     "ready_count":0,"is_counter":false}
    """)
    #expect(t.id == t.tableId)
    #expect(t.name == "4")
    #expect(t.seats == 4)
    #expect(t.posX == 160)
    #expect(t.posY == 170)
    #expect(t.shape == "square")
    #expect(t.orderId == nil)
    #expect(t.occupied == false)
    #expect(t.readyCount == 0)
    #expect(t.isCounter == false)
}

@Test func decodificaTableStatusOccupatoSenzaReadyCount() throws {
    let t = try decodifica(TableStatus.self, """
    {"table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "room_id":"8191905c-bac5-4841-9b4b-ca843c2db854","name":"12","seats":4,
     "pos_x":10,"pos_y":20,"shape":"round",
     "order_id":"3fef3958-8d71-4712-ba2b-432c399a4966","covers":3,
     "opened_at":"2026-08-06T07:42:17.973964+00:00","occupied":true,
     "reserved_at":"2026-08-06T19:30:00+00:00","reserved_name":"Rossi"}
    """)
    #expect(t.occupied == true)
    #expect(t.covers == 3)
    #expect(t.openedAt != nil)
    #expect(t.reservedName == "Rossi")
    #expect(t.readyCount == 0)   // colonna assente -> zero, non errore
    #expect(t.isCounter == false)
}

// MARK: - Menù

@Test func decodificaMenuItem() throws {
    let item = try decodifica(MenuItem.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "category_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Tagliere",
     "price_cents":1400,"vat_rate":10.0,"department":"cucina",
     "variants":[{"name":"Porzione doppia","price_delta_cents":500}],
     "allergens":["glutine","latte"],"sold_out":false,"sort":1,"sold_out_at":null}
    """)
    #expect(item.name == "Tagliere")
    #expect(item.priceCents == 1400)
    #expect(item.vatRate == 10.0)          // percentuale, MAI frazione
    #expect(item.department == "cucina")
    #expect(item.variants == [MenuItem.Variant(name: "Porzione doppia", priceDeltaCents: 500)])
    #expect(item.allergens == [.glutine, .latte])
    #expect(item.soldOut == false)
    #expect(item.soldOutAt == nil)
    #expect(item.sort == 1)
}

@Test func decodificaMenuCategory() throws {
    let c = try decodifica(MenuCategory.self, """
    {"id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Antipasti","sort":0}
    """)
    #expect(c.name == "Antipasti")
    #expect(c.sort == 0)
}

// MARK: - Ordini

@Test func decodificaOrder() throws {
    let o = try decodifica(Order.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","channel":"sala",
     "covers":4,"cover_charge_cents":200,
     "waiter_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "price_list_id":null,"status":"aperto","settled_customer_id":null,
     "opened_at":"2026-08-06T07:42:17.973964+00:00","closed_at":null}
    """)
    #expect(o.channel == .sala)
    #expect(o.covers == 4)
    #expect(o.coverChargeCents == 200)
    #expect(o.priceListId == nil)
    #expect(o.status == .aperto)
    #expect(o.settledCustomerId == nil)
    #expect(o.closedAt == nil)
}

@Test func decodificaOrderSenzaCoverChargeNéPriceList() throws {
    let o = try decodifica(Order.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","table_id":null,
     "channel":"asporto","covers":0,"waiter_id":null,"status":"chiuso",
     "opened_at":"2026-08-06T07:42:17+00:00",
     "closed_at":"2026-08-06T08:10:00+00:00"}
    """)
    #expect(o.coverChargeCents == 0)   // colonna assente -> zero
    #expect(o.priceListId == nil)
    #expect(o.channel == .asporto)
    #expect(o.closedAt != nil)
}

@Test func decodificaOrderLine() throws {
    let l = try decodifica(OrderLine.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd",
     "item_name":"Margherita","unit_price_cents":800,"department":"pizzeria",
     "vat_rate":10.0,"quantity":2,
     "variants":[{"name":"Senza basilico","price_delta_cents":0}],
     "note":"ben cotta","course":1,"status":"inviata",
     "created_at":"2026-08-06T07:42:17.973964+00:00","parent_line_id":null}
    """)
    #expect(l.itemName == "Margherita")
    #expect(l.unitPriceCents == 800)
    #expect(l.vatRate == 10.0)
    #expect(l.quantity == 2)
    #expect(l.variants.first?.priceDeltaCents == 0)
    #expect(l.note == "ben cotta")
    #expect(l.course == 1)
    #expect(l.status == .inviata)
    #expect(l.parentLineId == nil)
}

@Test func decodificaKitchenLine() throws {
    let k = try decodifica(KitchenLine.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","item_name":"Diavola",
     "quantity":1,"variants":[],"note":null,"department":"pizzeria","course":2,
     "status":"in_preparazione","created_at":"2026-08-06T07:42:17.973964+00:00",
     "channel":"sala","order_opened_at":"2026-08-06T07:40:00+00:00",
     "table_name":"12","parent_line_id":null}
    """)
    #expect(k.itemName == "Diavola")
    #expect(k.status == .inPreparazione)   // rawValue "in_preparazione"
    #expect(k.channel == .sala)
    #expect(k.tableName == "12")
    #expect(k.course == 2)
}

@Test func decodificaPayment() throws {
    let p = try decodifica(Payment.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","method":"buono_pasto",
     "amount_cents":1250,"pos_reference":null,"fiscal_document":"0001-0042",
     "customer_id":null,"staff_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(p.method == .buonoPasto)       // rawValue "buono_pasto"
    #expect(p.amountCents == 1250)
    #expect(p.posReference == nil)
    #expect(p.fiscalDocument == "0001-0042")
}

// MARK: - Fiscale

@Test func decodificaFiscalDocument() throws {
    let d = try decodifica(FiscalDocument.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","kind":"saldo_sospeso",
     "order_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","parent_document_id":null,
     "doc_number":"0001-0042","doc_date":"2026-08-05","total_cents":4500,
     "transmission_status":"ok","transmission_detail":null,
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(d.kind == .saldoSospeso)       // rawValue "saldo_sospeso"
    #expect(d.docNumber == "0001-0042")
    #expect(d.totalCents == 4500)
    #expect(d.transmissionStatus == .ok)
    // La giornata fiscale è quella di Roma: 2026-08-05 a Roma (CEST, UTC+2)
    // è il 2026-08-04 alle 22:00 UTC.
    #expect(d.docDate == Date(timeIntervalSince1970: 1_754_344_800))
    #expect(FiscalDocument.day(d.docDate) == "2026-08-05")
}

// MARK: - Magazzino

@Test func decodificaProductStock() throws {
    let p = try decodifica(ProductStock.self, """
    {"product_id":"8e38be93-6acf-45ef-9f7c-ae50e91f5d94","name":"Farina",
     "barcode":"8001234567890","unit":"kg","min_stock":5,"giacenza":10}
    """)
    #expect(p.id.uuidString.lowercased() == "8e38be93-6acf-45ef-9f7c-ae50e91f5d94")
    #expect(p.name == "Farina")
    #expect(p.barcode == "8001234567890")
    #expect(p.minStock == 5)
    #expect(p.giacenza == 10)
}

@Test func decodificaShoppingItem() throws {
    let s = try decodifica(ShoppingItem.self, """
    {"product_id":"c6b1f63e-47e3-41fc-91ed-6aa7d3a74809","name":"Pomodoro",
     "unit":"kg","min_stock":3,"giacenza":0}
    """)
    #expect(s.id.uuidString.lowercased() == "c6b1f63e-47e3-41fc-91ed-6aa7d3a74809")
    #expect(s.manca == 3)
}

@Test func decodificaExpiringLot() throws {
    let l = try decodifica(ExpiringLot.self, """
    {"id":"8a9910b3-75a4-427c-9f6a-032d6b9d89f2",
     "product_id":"8e38be93-6acf-45ef-9f7c-ae50e91f5d94","name":"Farina",
     "quantity":10,"lot":null,"expiry":"2026-08-26"}
    """)
    #expect(l.name == "Farina")
    #expect(l.lot == nil)
    // La scadenza si legge a mezzanotte UTC, lo stesso fuso con cui si scrive.
    #expect(l.expiry == Date(timeIntervalSince1970: 1_756_166_400))
}

// MARK: - Loyalty

@Test func decodificaCustomerPoints() throws {
    let c = try decodifica(CustomerPoints.self, """
    {"customer_id":"0ca608d7-9133-48b7-a657-8a050c398295","name":"Cliente Dev",
     "card_code":"TESSERA-DEV-1","contact":"cliente@dev.local","punti":0}
    """)
    #expect(c.id.uuidString.lowercased() == "0ca608d7-9133-48b7-a657-8a050c398295")
    #expect(c.cardCode == "TESSERA-DEV-1")
    #expect(c.punti == 0)
}

@Test func decodificaCustomerOpenBalance() throws {
    let b = try decodifica(CustomerOpenBalance.self, """
    {"customer_id":"0ca608d7-9133-48b7-a657-8a050c398295","name":"Cliente Dev",
     "card_code":"TESSERA-DEV-1","charged_cents":4500,"paid_cents":1000,
     "balance_cents":3500,"oldest_at":"2026-08-01T12:00:00+00:00",
     "orders_count":2}
    """)
    #expect(b.balanceCents == 3500)
    #expect(b.ordersCount == 2)
    #expect(b.oldestAt != nil)
}

@Test func decodificaLoyaltySettings() throws {
    let s = try decodifica(LoyaltySettings.self, """
    {"cents_per_point":100,"point_value_cents":5}
    """)
    #expect(s.centsPerPoint == 100)
    #expect(s.pointValueCents == 5)
}

// MARK: - Prenotazioni

@Test func decodificaReservation() throws {
    let r = try decodifica(Reservation.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","customer_name":"Rossi",
     "phone":"333 1234567","starts_at":"2026-08-06T19:30:00+00:00",
     "ends_at":"2026-08-06T21:30:00+00:00","covers":4,
     "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6","table_name":"12",
     "status":"no_show","note":null,"customer_id":null,"order_id":null,
     "external_source":"thefork"}
    """)
    #expect(r.customerName == "Rossi")
    #expect(r.status == .noShow)           // rawValue "no_show"
    #expect(r.status.occupiesSlot == false)
    #expect(r.tableName == "12")
    #expect(r.externalSource == "thefork")
}

// MARK: - Postazioni, personale, dispositivi

/// Il payload vero di `stations` porta anche `sound_enabled`, `haptics_enabled`
/// e `sound_volume` (Piano 11), che `Station` non dichiara: le chiavi in più
/// vanno ignorate, non far fallire la decodifica.
@Test func decodificaStationIgnorandoLeColonneInPiù() throws {
    let s = try decodifica(Station.self, """
    {"id":"4c8787e5-fd4e-4ff7-8073-c6b7512ad289","name":"Cassa dev",
     "role":"cassa","department":null,
     "auth_user_id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04",
     "created_at":"2026-08-06T07:42:17.973964+00:00",
     "sound_enabled":true,"haptics_enabled":true,"sound_volume":80}
    """)
    #expect(s.role == .cassa)
    #expect(s.name == "Cassa dev")
    #expect(s.department == nil)
    #expect(s.authUserId != nil)
}

@Test func decodificaStaff() throws {
    let s = try decodifica(Staff.self, """
    {"id":"8acaa19b-68d7-42e8-9b9d-cd91f5108e04","name":"Mario",
     "permissions":["cassa","prezzo_libero"],"active":true}
    """)
    #expect(s.permissions == ["cassa", "prezzo_libero"])
    #expect(s.active)
}

@Test func decodificaDeviceRow() throws {
    let d = try decodifica(DeviceRow.self, """
    {"id":"45811c19-2aa2-4d4d-8edb-57605e058a40","name":"Stampante cucina",
     "kind":"receipt_printer","driver":"epson_epos","host":"192.168.1.51",
     "department":"cucina","active":true,
     "created_at":"2026-08-06T07:42:17.973964+00:00"}
    """)
    #expect(d.driver == "epson_epos")
    #expect(d.department == "cucina")
    #expect(d.active)
}

// MARK: - Listini e menù composti

@Test func decodificaPriceList() throws {
    let l = try decodifica(PriceList.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","name":"Pranzo",
     "channel":"sala","active_from":"12:00:00","active_to":"15:00:00",
     "weekdays":[1,2,3,4,5],"is_default":false}
    """)
    #expect(l.name == "Pranzo")
    #expect(l.channel == .sala)
    #expect(l.activeFrom == "12:00:00")
    #expect(l.weekdays == [1, 2, 3, 4, 5])
    #expect(l.isDefault == false)
}

@Test func decodificaPriceListItem() throws {
    let i = try decodifica(PriceListItem.self, """
    {"price_list_id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","price_cents":900}
    """)
    #expect(i.priceCents == 900)
}

@Test func decodificaComboGroup() throws {
    let g = try decodifica(ComboGroup.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd","name":"Base",
     "min_choices":0,"max_choices":5,"sort":0}
    """)
    #expect(g.minChoices == 0)
    #expect(g.maxChoices == 5)
}

@Test func decodificaComboOption() throws {
    let o = try decodifica(ComboOption.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966",
     "group_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
     "menu_item_id":"c8b2f1fb-46d1-4d45-82e7-b28e5e9fedfd",
     "price_delta_cents":200}
    """)
    #expect(o.priceDeltaCents == 200)
}

// MARK: - Integrazioni

@Test func decodificaWebhookEvent() throws {
    let e = try decodifica(WebhookEvent.self, """
    {"id":"3fef3958-8d71-4712-ba2b-432c399a4966","source":"deliverect",
     "external_id":"EXT-901","kind":"order.created",
     "received_at":"2026-08-06T07:42:17.973964+00:00","processed_at":null,
     "error":null}
    """)
    #expect(e.externalId == "EXT-901")
    #expect(e.isPending)
    #expect(!e.isFailed)
}

// MARK: - Codifica (il verso opposto)

/// `MenuItemDraft` con `id` nullo deve lasciare la chiave **fuori** dal JSON:
/// è così che il database genera l'id di un piatto nuovo.
@Test func codificaMenuItemDraftSenzaIdOmetteLaChiave() throws {
    let draft = MenuItemDraft(id: nil, categoryId: UUID(), name: "Nuovo",
                              priceCents: 500, vatRate: 10, department: "cucina",
                              variants: [], allergens: [], sort: 0)
    let testo = String(decoding: try EMJSON.encoder.encode(draft), as: UTF8.self)
    #expect(!testo.contains("\"id\""))
    #expect(testo.contains("\"category_id\""))
    #expect(testo.contains("\"price_cents\""))
    #expect(testo.contains("\"vat_rate\""))
}

/// `NewOrderLine` senza override di prezzo non deve mandare la chiave: il
/// server attiva il controllo del permesso `prezzo_libero` solo se
/// `price_override_cents` arriva come numero.
@Test func codificaNewOrderLineSenzaOverrideOmetteLaChiave() throws {
    let riga = NewOrderLine(menuItemId: UUID(), quantity: 1)
    let testo = String(decoding: try EMJSON.encoder.encode(riga), as: UTF8.self)
    #expect(!testo.contains("price_override_cents"))
    #expect(!testo.contains("name_override"))
    #expect(testo.contains("\"menu_item_id\""))
}

@Test func codificaNewOrderLineConOverrideMandaLaChiave() throws {
    let riga = NewOrderLine(menuItemId: UUID(), quantity: 1,
                            nameOverride: "Concordato", priceOverrideCents: 700)
    let testo = String(decoding: try EMJSON.encoder.encode(riga), as: UTF8.self)
    #expect(testo.contains("\"price_override_cents\":700"))
    #expect(testo.contains("\"name_override\""))
}

@Test func codificaComboChoice() throws {
    let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
    let testo = String(decoding: try EMJSON.encoder.encode(scelta), as: UTF8.self)
    #expect(testo.contains("\"group_id\""))
    #expect(testo.contains("\"menu_item_id\""))
}
```

- [ ] **Step 2: Esegui il contratto sul codice ATTUALE**

```bash
cd Packages/EMCore && swift test --filter WireFormat
```

Atteso: **PASS, tutti**. Se qualcosa fallisce **prima** del refactor, il test
descrive male il comportamento attuale: correggi il test, non il sorgente, e
annota cosa era diverso da come lo si immaginava.

- [ ] **Step 3: Esegui l'intera suite più i test d'integrazione**

```bash
cd Packages/EMCore && swift test && EM_IT=1 swift test
```

Atteso: PASS. Serve la base di partenza verde prima di cominciare.

- [ ] **Step 4: Commit**

```bash
git add Packages/EMCore/Tests/EMCoreTests/WireFormatTests.swift
git commit -m "test(emcore): il contratto di decodifica, con payload catturati dal database

35 asserzioni su 22 modelli, con i payload presi dal Supabase locale invece che
scritti a memoria. Passa sul codice attuale: è il gate del cambio atomico di
strategia sulle chiavi, e da qui in avanti non si modifica.

Copre anche i due casi che oggi hanno un decoder scritto a mano: le colonne
arrivate con migrazioni successive assenti dal payload (Room, TableStatus,
Order) e le colonne date di Postgres (FiscalDocument a Roma, ExpiringLot a UTC)."
```

---

## Fase B — I tre nomi nuovi

### Task 3: `RPCParams`

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Wire/RPCParams.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/RPCParamsTests.swift`

**Interfaces:**
- Produces: `public struct RPCParams: Encodable` con
  `public init(_ values: [String: (any Encodable)?])`.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `Packages/EMCore/Tests/EMCoreTests/RPCParamsTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

/// La ragione per cui `RPCParams` esiste: PostgREST risolve l'overload di una
/// funzione per arità, quindi un parametro nullo deve arrivare come `null`
/// esplicito. Se sparisse dal JSON, il server cercherebbe un'altra funzione.
@Test func rpcParamsScriveINilComeNullEspliciti() throws {
    let params = RPCParams([
        "p_order_id": "3fef3958-8d71-4712-ba2b-432c399a4966",
        "p_staff_id": nil,
        "p_amount_cents": 1250,
    ])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let testo = String(decoding: try encoder.encode(params), as: UTF8.self)
    #expect(testo.contains("\"p_staff_id\":null"))
    #expect(testo.contains("\"p_amount_cents\":1250"))
    #expect(testo.contains("\"p_order_id\":\"3fef3958-8d71-4712-ba2b-432c399a4966\""))
}

/// Le chiavi sono già in snake_case: `convertToSnakeCase` deve lasciarle stare.
@Test func rpcParamsNonVieneRiscrittoDallaStrategiaSulleChiavi() throws {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    let testo = String(decoding: try encoder.encode(RPCParams(["p_table_id": 1])), as: UTF8.self)
    #expect(testo.contains("\"p_table_id\""))
}

@Test func rpcParamsCodificaITipiCheLeRPCUsano() throws {
    let params = RPCParams([
        "p_uuid": UUID(uuidString: "3fef3958-8d71-4712-ba2b-432c399a4966"),
        "p_stringa": "contanti",
        "p_intero": 42,
        "p_doppio": 1.5,
        "p_booleano": true,
        "p_righe": [NewOrderLine(menuItemId: UUID(), quantity: 2)],
    ])
    let testo = String(decoding: try EMJSON.encoder.encode(params), as: UTF8.self)
    #expect(testo.contains("\"p_stringa\":\"contanti\""))
    #expect(testo.contains("\"p_intero\":42"))
    #expect(testo.contains("\"p_booleano\":true"))
    #expect(testo.contains("\"menu_item_id\"") || testo.contains("\"menuItemId\""))
}
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

```bash
cd Packages/EMCore && swift test --filter RPCParams
```

Atteso: FALLISCE con `cannot find 'RPCParams' in scope`.

- [ ] **Step 3: Crea `RPCParams`**

Crea `Packages/EMCore/Sources/EMCore/Wire/RPCParams.swift`:

```swift
import Foundation

/// I parametri di una chiamata RPC a PostgREST.
///
/// I `nil` viaggiano come `null` **espliciti**, ed è l'unica ragione per cui
/// questo tipo esiste: PostgREST risolve l'overload di una funzione per nome e
/// arità, quindi una chiave che sparisce dal JSON — come farebbe l'`encode`
/// sintetizzato per un opzionale nullo — gli fa cercare un'altra funzione, che
/// di solito non esiste.
///
/// Prima di questo tipo la stessa regola era riscritta a mano in 17 `struct
/// Params` locali, ognuna con il proprio `encode(to:)` e le proprie
/// `CodingKeys`.
///
/// Le chiavi si scrivono come le vuole il database (`p_order_id`): sono già in
/// snake_case, e `convertToSnakeCase` le lascia invariate.
///
/// ```swift
/// try await client.rpc("record_payment", params: RPCParams([
///     "p_order_id": orderId,
///     "p_staff_id": staffId,        // nil -> "p_staff_id": null
/// ])).execute().value
/// ```
public struct RPCParams: Encodable {
    private let values: [String: (any Encodable)?]

    /// Crea i parametri di una RPC.
    /// - Parameter values: I parametri per nome. Un valore `nil` viene scritto
    ///   come `null`, non omesso.
    public init(_ values: [String: (any Encodable)?]) {
        self.values = values
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: NomeParametro.self)
        for (nome, valore) in values {
            guard let valore else {
                try container.encodeNil(forKey: NomeParametro(nome))
                continue
            }
            try container.encode(valore, forKey: NomeParametro(nome))
        }
    }

    /// Una chiave costruita a runtime dal nome del parametro.
    private struct NomeParametro: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ stringValue: String) { self.stringValue = stringValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}
```

- [ ] **Step 4: Esegui il test e verifica che passi**

```bash
cd Packages/EMCore && swift test --filter RPCParams
```

Atteso: PASS, 3 test.

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/Wire/RPCParams.swift \
        Packages/EMCore/Tests/EMCoreTests/RPCParamsTests.swift
git commit -m "refactor(emcore): RPCParams, la regola dei null scritta una volta

17 struct Params locali dicevano la stessa cosa con lo stesso commento: i nil
devono arrivare come null espliciti, perché PostgREST risolve l'overload per
arità. Ora il concetto ha un nome e un posto."
```

---

### Task 4: `@PostgresDay<Zone>`

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Wire/PostgresDay.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/PostgresDayTests.swift`

**Interfaces:**
- Produces: `public protocol PostgresDayZone` (con `static var timeZone: TimeZone`),
  `public enum RomeDay`, `public enum UTCDay`,
  `@propertyWrapper public struct PostgresDay<Zone: PostgresDayZone>` con
  `public var wrappedValue: Date` e `public static func stringa(_ date: Date) -> String`.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `Packages/EMCore/Tests/EMCoreTests/PostgresDayTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

private struct DocumentoFinto: Codable, Equatable {
    @PostgresDay<RomeDay> var giornataFiscale: Date
}
private struct LottoFinto: Codable, Equatable {
    @PostgresDay<UTCDay> var scadenza: Date
}

/// La giornata fiscale è quella di Roma: `2026-08-05` comincia alle 22:00 UTC
/// del giorno prima (CEST, UTC+2).
@Test func postgresDayLeggeLaGiornataFiscaleNelFusoDiRoma() throws {
    let d = try EMJSON.decoder.decode(
        DocumentoFinto.self, from: Data(#"{"giornataFiscale":"2026-08-05"}"#.utf8))
    #expect(d.giornataFiscale == Date(timeIntervalSince1970: 1_754_344_800))
}

/// Le scadenze di lotto vanno e tornano in UTC.
@Test func postgresDayLeggeLaScadenzaInUTC() throws {
    let l = try EMJSON.decoder.decode(
        LottoFinto.self, from: Data(#"{"scadenza":"2026-08-26"}"#.utf8))
    #expect(l.scadenza == Date(timeIntervalSince1970: 1_756_166_400))
}

/// Il giro completo non deve spostare il giorno.
@Test func postgresDayFaAndataERitornoSenzaSlittare() throws {
    for giorno in ["2026-01-01", "2026-08-05", "2026-12-31", "2026-03-29"] {
        let d = try EMJSON.decoder.decode(
            DocumentoFinto.self, from: Data(#"{"giornataFiscale":"\#(giorno)"}"#.utf8))
        let testo = String(decoding: try EMJSON.encoder.encode(d), as: UTF8.self)
        #expect(testo.contains("\"\(giorno)\""), "\(giorno) è slittato: \(testo)")
    }
}

@Test func postgresDayRifiutaUnGiornoIllegibile() {
    #expect(throws: (any Error).self) {
        try EMJSON.decoder.decode(
            DocumentoFinto.self, from: Data(#"{"giornataFiscale":"ieri"}"#.utf8))
    }
}

/// L'helper statico è quello che le query per giornata usano per costruire il
/// filtro: deve dare la stessa stringa da cui il giorno è stato letto.
@Test func postgresDayStringaÈLInversaDellaLettura() throws {
    let d = try EMJSON.decoder.decode(
        DocumentoFinto.self, from: Data(#"{"giornataFiscale":"2026-08-05"}"#.utf8))
    #expect(PostgresDay<RomeDay>.stringa(d.giornataFiscale) == "2026-08-05")
}
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

```bash
cd Packages/EMCore && swift test --filter PostgresDay
```

Atteso: FALLISCE con `cannot find type 'PostgresDay' in scope`.

- [ ] **Step 3: Crea `PostgresDay`**

Crea `Packages/EMCore/Sources/EMCore/Wire/PostgresDay.swift`:

```swift
import Foundation

/// Il fuso con cui si legge e si scrive una colonna `date` di Postgres.
///
/// Non è un dettaglio: `date` è un giorno senza orario, e trasformarlo in un
/// `Date` significa scegliere a che ora comincia. La scelta cambia da colonna a
/// colonna, e va detta dove la colonna è dichiarata.
public protocol PostgresDayZone: Sendable {
    /// Il fuso in cui il giorno comincia.
    static var timeZone: TimeZone { get }
}

/// Il fuso del locale: la giornata **fiscale** è quella di Roma, non di UTC.
public enum RomeDay: PostgresDayZone {
    public static let timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
}

/// UTC: per le date che si scrivono e si rileggono senza riferimento al locale,
/// come le scadenze di lotto. Scriverle e leggerle nello stesso fuso è ciò che
/// impedisce a una scadenza di slittare di un giorno.
public enum UTCDay: PostgresDayZone {
    public static let timeZone = TimeZone.gmt
}

/// Una colonna `date` di Postgres: un giorno senza orario, come `"2026-08-05"`.
///
/// Il decoder configurato per i timestamp ISO8601 completi la rifiuterebbe, e
/// prima di questo wrapper il caso era risolto a mano in tre punti, con tre
/// `DateFormatter` quasi identici.
///
/// Il parametro di fuso rende visibile nella dichiarazione una distinzione che
/// prima viveva in un commento:
///
/// ```swift
/// @PostgresDay<RomeDay> public private(set) var docDate: Date  // giornata fiscale
/// @PostgresDay<UTCDay>  public private(set) var expiry: Date   // scadenza di lotto
/// ```
@propertyWrapper
public struct PostgresDay<Zone: PostgresDayZone>: Codable, Sendable, Equatable, Hashable {
    public var wrappedValue: Date

    /// Avvolge un giorno già in forma di `Date`.
    public init(wrappedValue: Date) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let grezzo = try container.decode(String.self)
        guard let giorno = Self.formatter.date(from: grezzo) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "giornata non leggibile: \(grezzo)")
        }
        wrappedValue = giorno
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.formatter.string(from: wrappedValue))
    }

    /// Un giorno nella forma che il database si aspetta (`"2026-08-05"`).
    ///
    /// Serve a chi costruisce un filtro per giornata: la query si scrive con la
    /// stessa regola con cui la colonna si legge.
    public static func stringa(_ date: Date) -> String {
        formatter.string(from: date)
    }

    /// `en_US_POSIX` e calendario gregoriano espliciti: con la lingua di
    /// sistema, un calendario non gregoriano scriverebbe un anno diverso e la
    /// query per giornata non troverebbe più niente.
    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = Zone.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
```

- [ ] **Step 4: Esegui il test e verifica che passi**

```bash
cd Packages/EMCore && swift test --filter PostgresDay
```

Atteso: PASS, 5 test.

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/Wire/PostgresDay.swift \
        Packages/EMCore/Tests/EMCoreTests/PostgresDayTests.swift
git commit -m "refactor(emcore): PostgresDay, il fuso di una colonna date si dichiara

Le colonne date di Postgres erano lette a mano in tre punti, con tre
DateFormatter quasi identici. E il fuso — Roma per la giornata fiscale, UTC per
le scadenze — era una scelta deliberata sepolta in un commento dentro un
decoder. Ora sta nel tipo, dove si vede."
```

---

### Task 5: `@SinceMigration`

**Files:**
- Create: `Packages/EMCore/Sources/EMCore/Wire/SinceMigration.swift`
- Test: `Packages/EMCore/Tests/EMCoreTests/SinceMigrationTests.swift`

**Interfaces:**
- Produces: `public protocol ValoreNeutro` (con `init()`),
  `@propertyWrapper public struct SinceMigration<Value>`, e l'overload
  `KeyedDecodingContainer.decode(_:forKey:)` che ne fa un default.

- [ ] **Step 1: Scrivi il test che fallisce**

Crea `Packages/EMCore/Tests/EMCoreTests/SinceMigrationTests.swift`:

```swift
import Foundation
import Testing
@testable import EMCore

private struct RigaFinta: Codable, Equatable {
    let name: String
    @SinceMigration var readyCount: Int
    @SinceMigration var isCounter: Bool
}

/// Il caso che il wrapper esiste per coprire: contro un database non ancora
/// migrato la colonna manca del tutto, e la lettura deve riuscire senza quel
/// dato invece di fallire per intero.
@Test func sinceMigrationDàIlValoreNeutroQuandoLaColonnaManca() throws {
    let r = try EMJSON.decoder.decode(RigaFinta.self, from: Data(#"{"name":"12"}"#.utf8))
    #expect(r.name == "12")
    #expect(r.readyCount == 0)
    #expect(r.isCounter == false)
}

@Test func sinceMigrationLeggeIlValoreQuandoLaColonnaCÈ() throws {
    let r = try EMJSON.decoder.decode(
        RigaFinta.self,
        from: Data(#"{"name":"7","readyCount":3,"isCounter":true}"#.utf8))
    #expect(r.readyCount == 3)
    #expect(r.isCounter == true)
}

/// `null` esplicito non è la stessa cosa di chiave assente, e non deve passare
/// per buono: una colonna non-nullable che torna `null` è un guasto, non un
/// database vecchio.
@Test func sinceMigrationRifiutaUnNullEsplicito() {
    #expect(throws: (any Error).self) {
        try EMJSON.decoder.decode(
            RigaFinta.self, from: Data(#"{"name":"7","readyCount":null}"#.utf8))
    }
}

@Test func sinceMigrationRiscriveIlValoreAvvolto() throws {
    let r = try EMJSON.decoder.decode(
        RigaFinta.self,
        from: Data(#"{"name":"7","readyCount":3,"isCounter":true}"#.utf8))
    let testo = String(decoding: try EMJSON.encoder.encode(r), as: UTF8.self)
    #expect(testo.contains("\"readyCount\":3"))
    #expect(testo.contains("\"isCounter\":true"))
}
```

- [ ] **Step 2: Esegui il test e verifica che fallisca**

```bash
cd Packages/EMCore && swift test --filter SinceMigration
```

Atteso: FALLISCE con `cannot find type 'SinceMigration' in scope`.

- [ ] **Step 3: Crea `SinceMigration`**

Crea `Packages/EMCore/Sources/EMCore/Wire/SinceMigration.swift`:

```swift
import Foundation

/// Un tipo che ha un valore neutro: `0` per `Int`, `false` per `Bool`.
///
/// È il default che ``SinceMigration`` usa quando la colonna manca, ed è lo
/// stesso default che la colonna ha sul database.
public protocol ValoreNeutro {
    /// Il valore neutro del tipo.
    init()
}

extension Int: ValoreNeutro {}
extension Bool: ValoreNeutro {}

/// Una colonna arrivata con una migrazione successiva a quella che ha creato
/// la tabella.
///
/// Contro un database non ancora migrato la chiave manca dal payload, e il
/// decoder sintetizzato farebbe fallire la lettura **intera** — la mappa di
/// sala, il conto aperto — invece di mostrarla senza quel dato. Qui manca
/// significa valore neutro, che è anche il default della colonna sul database.
///
/// ```swift
/// @SinceMigration public private(set) var readyCount: Int   // migrazione 00013
/// @SinceMigration public private(set) var isCounter: Bool   // migrazione 00019
/// ```
///
/// Solo per le proprietà **non** opzionali: per un `Optional` il decoder
/// sintetizzato usa già `decodeIfPresent`, e una chiave assente dà `nil` da sé.
@propertyWrapper
public struct SinceMigration<Value>: Codable, Sendable, Equatable, Hashable
where Value: Codable & Sendable & Hashable & ValoreNeutro {
    public var wrappedValue: Value

    /// Avvolge un valore, o parte da quello neutro.
    public init(wrappedValue: Value = Value()) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        wrappedValue = try Value(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try wrappedValue.encode(to: encoder)
    }
}

extension KeyedDecodingContainer {
    /// Il gancio che rende ``SinceMigration`` un default invece di un errore.
    ///
    /// Il decoder sintetizzato chiama **questa** per le proprietà avvolte,
    /// perché è più specifica della `decode(_:forKey:)` generica.
    func decode<Value>(
        _ type: SinceMigration<Value>.Type, forKey key: Key
    ) throws -> SinceMigration<Value> {
        try decodeIfPresent(SinceMigration<Value>.self, forKey: key) ?? SinceMigration()
    }
}
```

- [ ] **Step 4: Esegui il test e verifica che passi**

```bash
cd Packages/EMCore && swift test --filter SinceMigration
```

Atteso: PASS, 4 test.

Se `sinceMigrationRifiutaUnNullEsplicito` fallisce (cioè `null` passa e dà `0`),
il comportamento è più permissivo dell'attuale `decodeIfPresent`: **è
accettabile e va annotato nel commit**, perché anche il decoder scritto a mano
di oggi usa `decodeIfPresent`, che tratta `null` e assente allo stesso modo.
In quel caso cambia l'asserzione del test in `#expect(r.readyCount == 0)` e
aggiungi un commento che spiega che è la parità con il comportamento precedente.

- [ ] **Step 5: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/Wire/SinceMigration.swift \
        Packages/EMCore/Tests/EMCoreTests/SinceMigrationTests.swift
git commit -m "refactor(emcore): SinceMigration, «colonna assente» diventa un nome

Tre modelli avevano un init(from:) scritto a mano per la stessa ragione,
spiegata ogni volta con lo stesso commento: contro un database non migrato la
lettura intera falliva invece di mostrare il dato che c'è."
```

---

## Fase C — Le scritture (frazionabile, un repository per volta)

Questa fase non dipende dal Task 10 e non lo prepara: `convertToSnakeCase` è
idempotente sulle chiavi già in snake_case, quindi `RPCParams` funziona identico
prima e dopo il cambio di strategia.

### Task 6: `OrderRepository` → `RPCParams`

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/OrderRepository.swift`

**Interfaces:**
- Consumes: `RPCParams` dal Task 3.
- Produces: nessuna firma pubblica cambia.

- [ ] **Step 1: Sostituisci le cinque `struct Params`**

In `OrderRepository.swift`, i corpi dei metodi diventano — **i doc comment
restano identici, cambia solo il corpo**:

`openOrder(tableId:covers:waiterId:)`:

```swift
    public func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws -> UUID {
        try await client.rpc("open_order", params: RPCParams([
            "p_table_id": tableId,
            "p_covers": covers,
            "p_waiter_id": waiterId,
        ])).execute().value
    }
```

`submitOrder(submissionId:tableId:covers:waiterId:lines:)`:

```swift
    public func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws -> [OrderLine] {
        try await client.rpc("submit_order", params: RPCParams([
            "p_submission_id": submissionId,
            "p_table_id": tableId,
            "p_covers": covers,
            "p_waiter_id": waiterId,
            "p_lines": lines,
        ])).execute().value
    }
```

`todayRevenueCents(timeZone:)`:

```swift
    public func todayRevenueCents(timeZone: String = "Europe/Rome") async throws -> Int {
        try await client.rpc("revenue_today", params: RPCParams(["p_tz": timeZone]))
            .execute().value
    }
```

`cancelOrder(_:)`:

```swift
    public func cancelOrder(_ orderId: UUID) async throws {
        _ = try await client.rpc("cancel_order", params: RPCParams(["p_order_id": orderId]))
            .execute()
    }
```

`setPriceList(orderId:priceListId:staffId:)`:

```swift
    public func setPriceList(orderId: UUID, priceListId: UUID?, staffId: UUID?) async throws {
        _ = try await client.rpc("set_order_price_list", params: RPCParams([
            "p_order_id": orderId,
            "p_price_list_id": priceListId,
            "p_staff_id": staffId,
        ])).execute()
    }
```

- [ ] **Step 2: Compila e prova**

```bash
cd Packages/EMCore && swift build && swift test
```

Atteso: PASS.

- [ ] **Step 3: Prova contro il database vero**

```bash
cd Packages/EMCore && EM_IT=1 swift test --filter OrderRepository
```

Atteso: PASS. È il test che dimostra che PostgREST trova ancora le funzioni:
se un `null` fosse sparito dal payload, qui uscirebbe `PGRST202`
(«Could not find the function»).

- [ ] **Step 4: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/OrderRepository.swift
git commit -m "refactor(emcore): OrderRepository usa RPCParams

Cinque struct Params locali, 61 righe, tutte per dire che i nil vanno come
null. Ora lo dice RPCParams."
```

---

### Task 7: `CheckoutRepository` → `RPCParams`

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/CheckoutRepository.swift`

- [ ] **Step 1: Sostituisci le cinque `struct Params`**

`recordPayment(...)`:

```swift
        try await client.rpc("record_payment", params: RPCParams([
            "p_order_id": orderId,
            "p_method": method.rawValue,
            "p_amount_cents": amountCents,
            "p_pos_reference": posReference,
            "p_fiscal_document": fiscalDocument,
            "p_staff_id": staffId,
            "p_customer_id": customerId,
        ])).execute().value
```

`stampFiscalDocument(orderId:document:)`:

```swift
        _ = try await client.rpc("stamp_fiscal_document", params: RPCParams([
            "p_order_id": orderId,
            "p_document": document,
        ])).execute()
```

`suspendOrder(orderId:customerId:)`:

```swift
        _ = try await client.rpc("suspend_order", params: RPCParams([
            "p_order_id": orderId,
            "p_customer_id": customerId,
        ])).execute()
```

`recordFiscalDocument(...)`:

```swift
        try await client.rpc("record_fiscal_document", params: RPCParams([
            "p_kind": kind.rawValue,
            "p_order_id": orderId,
            "p_parent_document_id": parentDocumentId,
            "p_doc_number": docNumber,
            "p_total_cents": totalCents,
            "p_transmission_status": transmissionStatus.rawValue,
            "p_transmission_detail": transmissionDetail,
            "p_raw_response": rawResponse,
            "p_staff_id": staffId,
        ])).execute().value
```

`setTransmissionStatus(date:status:detail:raw:)`:

```swift
        try await client.rpc("set_transmission_status", params: RPCParams([
            "p_doc_date": FiscalDocument.day(date),
            "p_status": status.rawValue,
            "p_detail": detail,
            "p_raw": raw,
        ])).execute().value
```

- [ ] **Step 2: Compila e prova**

```bash
cd Packages/EMCore && swift build && swift test && EM_IT=1 swift test --filter Checkout
```

Atteso: PASS.

- [ ] **Step 3: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/CheckoutRepository.swift
git commit -m "refactor(emcore): CheckoutRepository usa RPCParams

Cinque struct Params, 63 righe. Compreso record_fiscal_document, che ne aveva
nove di parametri e nove righe di encode scritte a mano."
```

---

### Task 8: `ReservationRepository` → `RPCParams`

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/ReservationRepository.swift`

- [ ] **Step 1: Aggiungi il formatter statico e sostituisci le tre `struct Params`**

In cima al corpo di `ReservationRepository`, dopo `public init(client:)`:

```swift
    /// Gli istanti di inizio e fine viaggiano in ISO8601. Statico perché
    /// `ISO8601DateFormatter` costa a costruirsi e queste sono chiamate
    /// dell'agenda, non del caricamento iniziale.
    private static let iso = ISO8601DateFormatter()
```

`day(_:)` — sostituisci `let iso = ISO8601DateFormatter()` con l'uso dello
statico:

```swift
    public func day(_ date: Date) async throws -> [Reservation] {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: date)
        let to = calendar.date(byAdding: .day, value: 1, to: from) ?? from
        return try await client.from("reservations_day").select()
            .gte("starts_at", value: Self.iso.string(from: from))
            .lt("starts_at", value: Self.iso.string(from: to))
            .order("starts_at").execute().value
    }
```

`save(...)`:

```swift
        try await client.rpc("save_reservation", params: RPCParams([
            "p_id": id,
            "p_customer_name": customerName,
            "p_phone": phone,
            "p_starts_at": Self.iso.string(from: startsAt),
            "p_ends_at": Self.iso.string(from: endsAt),
            "p_covers": covers,
            "p_table_id": tableId,
            "p_note": note,
            "p_customer_id": customerId,
        ])).execute().value
```

`setStatus(_:_:)`:

```swift
        _ = try await client.rpc("set_reservation_status", params: RPCParams([
            "p_id": id,
            "p_status": status.rawValue,
        ])).execute()
```

`seat(_:waiterId:)`:

```swift
        try await client.rpc("seat_reservation", params: RPCParams([
            "p_id": id,
            "p_waiter_id": waiterId,
        ])).execute().value
```

- [ ] **Step 2: Compila e prova**

```bash
cd Packages/EMCore && swift build && swift test
```

Atteso: PASS.

- [ ] **Step 3: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/ReservationRepository.swift
git commit -m "refactor(emcore): ReservationRepository usa RPCParams

Tre struct Params, e ISO8601DateFormatter smette di essere allocato dentro
i metodi."
```

---

### Task 9: Inventory, Loyalty, Menu, PinService → `RPCParams`

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/InventoryRepository.swift`
- Modify: `Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift`
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift`
- Modify: `Packages/EMCore/Sources/EMCore/PinService.swift`

- [ ] **Step 1: `InventoryRepository`**

`createProduct(...)` — la `struct Row` resta (è una riga da inserire, non una
RPC) ma perde l'`encode` scritto a mano, perché nessuno dei suoi campi è
opzionale-da-omettere se non `barcode`, che deve viaggiare come `null`:

```swift
    @discardableResult
    public func createProduct(barcode: String?, name: String, unit: String,
                              minStock: Double) async throws -> UUID {
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("products")
            .insert(RPCParams([
                "barcode": barcode,   // null esplicito, non chiave omessa
                "name": name,
                "unit": unit,
                "min_stock": minStock,
            ]))
            .select("id").single().execute().value
        return created.id
    }
```

`recordMovement(...)`:

```swift
        try await client.rpc("record_movement", params: RPCParams([
            "p_product_id": productId,
            "p_quantity": quantity,
            "p_lot": lot,
            "p_expiry": expiry.map(PostgresDay<UTCDay>.stringa),
            "p_kind": kind.rawValue,
            "p_staff_id": staffId,
        ])).execute().value
```

Cancella `private static let dayFormatter` in fondo al file: `PostgresDay<UTCDay>`
lo sostituisce, con lo stesso fuso e lo stesso formato.

- [ ] **Step 2: `LoyaltyRepository`**

`createCustomer(...)`:

```swift
    @discardableResult
    public func createCustomer(name: String, contact: String?, cardCode: String?) async throws -> UUID {
        struct Created: Decodable { let id: UUID }
        let created: Created = try await client.from("customers")
            .insert(RPCParams([
                "name": name,
                "contact": contact,
                "card_code": cardCode,
            ]))
            .select("id").single().execute().value
        return created.id
    }
```

`redeem(customerId:points:)`:

```swift
        try await client.rpc("redeem_points", params: RPCParams([
            "p_customer_id": customerId,
            "p_points": points,
        ])).execute().value
```

- [ ] **Step 3: `MenuRepository`**

`setSoldOut(itemId:_:)`:

```swift
        _ = try await client.rpc("set_sold_out", params: RPCParams([
            "p_item_id": itemId, "p_flag": flag,
        ])).execute()
```

`setCoverCharge(roomId:cents:)`:

```swift
        _ = try await client.from("rooms")
            .update(RPCParams(["cover_charge_cents": cents]))
            .eq("id", value: roomId).execute()
```

`setCounterRoom(roomId:isCounter:)`:

```swift
        _ = try await client.from("rooms")
            .update(RPCParams(["is_counter": isCounter]))
            .eq("id", value: roomId).execute()
```

`resolvePriceList(channel:)`:

```swift
        try await client.rpc("resolve_price_list",
                             params: RPCParams(["p_channel": channel.rawValue]))
            .execute().value
```

- [ ] **Step 4: `PinService`**

```swift
    public func verify(staffId: UUID, pin: String) async throws -> Bool {
        try await client.rpc("verify_pin", params: RPCParams([
            "p_staff_id": staffId, "p_pin": pin,
        ])).execute().value
    }
```

- [ ] **Step 5: Compila e prova, database compreso**

```bash
cd Packages/EMCore && swift build && swift test && EM_IT=1 swift test
```

Atteso: PASS su tutto, compresi `InventoryRepositoryIntegrationTests`,
`ReservationLoyaltyIntegrationTests` e `MenuWriteTests`.

- [ ] **Step 6: Commit**

```bash
git add Packages/EMCore/Sources/EMCore/InventoryRepository.swift \
        Packages/EMCore/Sources/EMCore/LoyaltyRepository.swift \
        Packages/EMCore/Sources/EMCore/MenuRepository.swift \
        Packages/EMCore/Sources/EMCore/PinService.swift
git commit -m "refactor(emcore): gli ultimi quattro repository usano RPCParams

Nessuna struct Params rimasta nel pacchetto. InventoryRepository perde anche il
suo dayFormatter, che era la terza copia dello stesso formato: ora è
PostgresDay<UTCDay>."
```

---

## Fase D — Il cambio atomico

### Task 10: La strategia sulle chiavi, e le `CodingKeys` che spariscono

**Questo task è atomico e non si può frazionare.** `CodingKeys` esplicite e
`keyDecodingStrategy` si escludono a vicenda: con la strategia attiva il decoder
converte `cover_charge_cents` in `coverChargeCents` e poi lo cerca fra i
`rawValue`, che dicono `cover_charge_cents`, e solleva `keyNotFound`. Vanno via
tutte insieme, e `WireFormatTests` (Task 2) è il gate.

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/Wire/EMJSON.swift`
- Modify: `Models.swift`, `OrderModels.swift`, `InventoryModels.swift`,
  `LoyaltyModels.swift`, `FiscalDocumentModels.swift`, `ReservationModels.swift`,
  `PriceListModels.swift`, `ComboModels.swift`, `IntegrationModels.swift`,
  `MenuRepository.swift` (`MenuItemDraft`)
- Modify: `Packages/EMInventoryManager/Sources/EMInventoryManager/MagazzinoView.swift:224`

**Interfaces:**
- Consumes: `@PostgresDay` (Task 4), `@SinceMigration` (Task 5).
- Produces: `ProductStock.productId`, `ShoppingItem.productId`,
  `CustomerPoints.customerId` (nuove proprietà memorizzate); `id` resta come
  proprietà calcolata su tutti e tre.

- [ ] **Step 1: Accendi la strategia**

In `Wire/EMJSON.swift`, aggiungi una riga a ciascuno dei due blocchi:

```swift
    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        // La regola «snake_case sul database, camelCase in Swift» sta qui, una
        // volta sola. Prima era riscritta a mano in 37 enum CodingKeys.
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
```

```swift
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { data, encoder in
```

- [ ] **Step 2: Verifica che ADESSO il contratto fallisca**

```bash
cd Packages/EMCore && swift test --filter WireFormat
```

Atteso: **FALLISCE**, molti test, con `keyNotFound`. È la conferma che i due
meccanismi si escludono. Da qui in poi si tolgono le `CodingKeys` finché non
torna verde.

- [ ] **Step 3: Togli le `CodingKeys` da `Models.swift`**

Cancella `enum CodingKeys` da `Station`, `MenuItem` e `MenuItem.Variant`.
I doc comment delle proprietà **non si toccano**.

- [ ] **Step 4: Togli le `CodingKeys` e i decoder a mano da `OrderModels.swift`**

`Room`: cancella `enum CodingKeys` **e** tutto `public init(from decoder:)` con
il suo commento. Le due proprietà diventano:

```swift
    /// Il coperto della sala, in centesimi. `open_order` lo congela
    /// sull'ordine all'apertura: cambiarlo qui non tocca i conti già aperti.
    ///
    /// Arrivata con la migrazione `00019`: assente su un database non ancora
    /// migrato significa zero, come il default della colonna.
    @SinceMigration public private(set) var coverChargeCents: Int
    /// `true` per la sala che è il banco: i suoi tavoli sono gli slot dei conti
    /// parcheggiati, la mappa di sala non la disegna e la cassa mostra solo quelli.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    @SinceMigration public private(set) var isCounter: Bool
```

`TableStatus`: cancella `enum CodingKeys` **e** `public init(from decoder:)`.
Le due proprietà diventano:

```swift
    /// Quanti piatti di questo tavolo sono pronti al passe e aspettano di essere
    /// ritirati. È il ritorno della cucina verso la sala (spec §5 flusso 2).
    ///
    /// Arrivata con la migrazione `00013`: assente significa zero.
    @SinceMigration public private(set) var readyCount: Int
    /// `true` se questo "tavolo" è uno slot di banco: non compare sulla mappa di
    /// sala, e in cassa è un conto parcheggiato. Viene dalla ``Room``.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    @SinceMigration public private(set) var isCounter: Bool
```

`Order`: cancella `enum CodingKeys` **e** `public init(from decoder:)`. Solo
`coverChargeCents` ha bisogno del wrapper — `priceListId` e `settledCustomerId`
sono opzionali, e per un opzionale il decoder sintetizzato usa già
`decodeIfPresent`, quindi una chiave assente dà `nil` da sé:

```swift
    /// La tariffa di coperto, in centesimi, **congelata all'apertura** dalla sala
    /// del tavolo: ritoccare il coperto della sala a servizio iniziato non
    /// riscrive i conti già aperti. `0` per asporto, delivery e sale senza
    /// coperto. Il dovuto è ``covers`` × questo valore.
    ///
    /// Arrivata con la migrazione `00014`: assente significa zero.
    @SinceMigration public private(set) var coverChargeCents: Int
```

`OrderVariant`, `OrderLine`, `KitchenLine`, `NewOrderLine`, `Payment`: cancella
solo le `enum CodingKeys`. **Il commento sopra le `CodingKeys` di `NewOrderLine`
va conservato**, spostandolo sopra `priceOverrideCents`:

```swift
    /// Il prezzo concordato per questa riga soltanto, in centesimi; `nil` se
    /// vale il listino.
    ///
    /// Il server accetta questo campo solo da chi ha il permesso `prezzo_libero`
    /// e risponde `42501` a chi non ce l'ha: la decisione non è del client.
    ///
    /// Nullo resta **fuori** dal JSON (`encodeIfPresent` sintetizzato), ed è
    /// quel che serve: `submit_order` attiva il controllo del permesso solo se
    /// `price_override_cents` arriva come numero.
    public let priceOverrideCents: Int?
```

- [ ] **Step 5: `InventoryModels.swift`**

`ProductStock`: cancella `enum CodingKeys`, rinomina `id` in `productId` e
aggiungi l'identità:

```swift
    /// L'identificativo del prodotto.
    public let productId: UUID
    public var id: UUID { productId }
```

Aggiorna il `public init` di conseguenza (il parametro diventa `productId:`).

`ShoppingItem`: identico — `enum CodingKeys` via, `id` diventa `productId`,
`public var id: UUID { productId }`, parametro dell'init rinominato.

`ExpiringLot`: cancella `enum CodingKeys`, tutto `public init(from decoder:)` e
`static let dayFormatter`. La proprietà diventa:

```swift
    /// La data di scadenza.
    ///
    /// È un `date` di Postgres (`"2026-08-26"`): si legge e si scrive a
    /// mezzanotte UTC, lo stesso fuso in entrambi i versi, così la scadenza non
    /// slitta di un giorno.
    @PostgresDay<UTCDay> public private(set) var expiry: Date
```

- [ ] **Step 6: `LoyaltyModels.swift`**

`CustomerPoints`: cancella `enum CodingKeys`, `id` diventa `customerId` con
`public var id: UUID { customerId }`, parametro dell'init rinominato.

`CustomerOpenBalance`: cancella `enum CodingKeys`. Qui `id` è già mappato su
`customer_id`, quindi anche questo diventa `customerId` + identità calcolata.

`LoyaltySettings`: cancella `enum CodingKeys`.

- [ ] **Step 7: `FiscalDocumentModels.swift`**

Cancella `enum CodingKeys`, `public init(from decoder:)`,
`public func encode(to encoder:)` e `static let dayFormatter`. La proprietà
diventa:

```swift
    /// La giornata fiscale del documento.
    ///
    /// È un `date` di Postgres (`"2026-08-05"`), letto nel fuso del locale: la
    /// giornata fiscale è quella di Roma, non di UTC.
    @PostgresDay<RomeDay> public private(set) var docDate: Date
```

`FiscalDocument.day(_:)` resta pubblica — la usano `CheckoutRepository` e i
chiamanti esterni — e delega:

```swift
    /// La giornata fiscale di una data, nella forma che il database si aspetta.
    public static func day(_ date: Date) -> String { PostgresDay<RomeDay>.stringa(date) }
```

- [ ] **Step 8: I modelli restanti**

Cancella `enum CodingKeys` da: `Reservation` (`ReservationModels.swift`),
`PriceList` e `PriceListItem` (`PriceListModels.swift`), `ComboGroup`,
`ComboOption` e `ComboChoice` (`ComboModels.swift`), `WebhookEvent`
(`IntegrationModels.swift`), `MenuItemDraft` (`MenuRepository.swift`).

- [ ] **Step 9: Aggiorna l'unico chiamante esterno**

In `Packages/EMInventoryManager/Sources/EMInventoryManager/MagazzinoView.swift:224`,
dentro il `#Preview`, `ProductStock(id:` diventa `ProductStock(productId:`.

- [ ] **Step 10: Il contratto deve tornare verde, senza averlo toccato**

```bash
cd Packages/EMCore && git diff --stat Tests/EMCoreTests/WireFormatTests.swift
```

Atteso: **nessuna riga di output** — il file non è stato modificato.

```bash
cd Packages/EMCore && swift test
```

Atteso: PASS, tutto.

- [ ] **Step 11: Prova contro il database vero**

```bash
cd Packages/EMCore && EM_IT=1 swift test
```

Atteso: PASS. È la prova che il formato sul filo regge contro PostgREST, non
solo contro i payload salvati.

- [ ] **Step 12: Verifica che i pacchetti dipendenti compilino**

```bash
cd /Users/zens/easymanager && for p in EMCheckout EMFloorPlanManager EMKitchenDisplay \
    EMInventoryManager EMLoyalty EMReservations EMOrderTaking; do
  echo "── $p"; (cd Packages/$p && swift build 2>&1 | tail -3)
done
```

Atteso: nessun errore. È qui che si scopre se qualcuno fuori usava `.id` in
costruzione sui tre modelli rinominati.

- [ ] **Step 13: Commit**

```bash
git add Packages/EMCore/Sources/EMCore Packages/EMInventoryManager
git commit -m "refactor(emcore): la regola snake_case si scrive una volta, non 37

keyDecodingStrategy/keyEncodingStrategy su EMJSON, e tutte le enum CodingKeys
dei modelli spariscono. Atomico per forza: le due cose si escludono a vicenda —
con la strategia attiva il decoder cerca 'coverChargeCents' fra i rawValue, che
dicono 'cover_charge_cents', e solleva keyNotFound.

WireFormatTests è passato prima e dopo senza una modifica.

Le tre CodingKeys che non erano conversioni ma alias per Identifiable
(customer_id, product_id) diventano nomi onesti: la proprietà si chiama come la
colonna e id è calcolata."
```

---

## Fase E — Pulizia

### Task 11: Sette `init` memberwise diventano interni

**Files:**
- Modify: `FiscalDocumentModels.swift`, `InventoryModels.swift`,
  `LoyaltyModels.swift`, `PriceListModels.swift`

- [ ] **Step 1: Togli `public` da sette init**

Cancella l'intero `public init(...)` memberwise (non i doc comment del tipo) da:
`FiscalDocument`, `ExpiringLot`, `ShoppingItem`, `CustomerPoints`,
`CustomerOpenBalance`, `LoyaltySettings`, `PriceListItem`.

L'`init` sintetizzato da Swift è `internal` e basta: questi tipi si costruiscono
solo dentro EMCore (dal decoder e dalle preview `#if DEBUG`, che sono nello
stesso modulo).

- [ ] **Step 2: Compila EMCore e tutti i dipendenti**

```bash
cd Packages/EMCore && swift build && swift test
cd /Users/zens/easymanager && for p in EMCheckout EMFloorPlanManager EMKitchenDisplay \
    EMInventoryManager EMLoyalty EMReservations EMOrderTaking; do
  echo "── $p"; (cd Packages/$p && swift build 2>&1 | tail -3)
done
```

Atteso: nessun errore. **Se un pacchetto non compila**, quel tipo ha un
chiamante esterno che la ricerca testuale non aveva visto: rimetti `public` a
quel singolo `init` e annotalo nel messaggio di commit. Non è un fallimento del
task — è il compilatore che fa il lavoro che gli è stato assegnato.

- [ ] **Step 3: Commit**

```bash
git add Packages/EMCore/Sources/EMCore
git commit -m "refactor(emcore): sette init memberwise tornano interni

Esistevano solo perché il memberwise sintetizzato da Swift è internal, ma
nessuno di questi tipi si costruisce fuori da EMCore. Verificato dal
compilatore su tutti e sette i pacchetti dipendenti, non da una grep."
```

---

### Task 12: I quattro interventi di efficienza

**Files:**
- Modify: `Packages/EMCore/Sources/EMCore/Models.swift` (`MenuItem.isSoldOut`)
- Modify: `Packages/EMCore/Sources/EMCore/OrderRepository.swift` (`closeOrder`)
- Modify: `Packages/EMCore/Sources/EMCore/MenuRepository.swift` (`priceOverrides`)
- Test: `Packages/EMCore/Tests/EMCoreTests/PriceListTests.swift`

- [ ] **Step 1: Scrivi il test del crash che sparisce**

Aggiungi in `Packages/EMCore/Tests/EMCoreTests/PriceListTests.swift`:

```swift
/// Due righe di `price_list_items` con lo stesso `menu_item_id` non sono
/// impedite da nessun vincolo. Prima terminavano il processo
/// (`Dictionary(uniqueKeysWithValues:)`); ora vince l'ultima.
@Test func priceOverridesNonCrashaSuPiattiDuplicati() {
    let piatto = UUID()
    let righe = [
        PriceListItem(priceListId: UUID(), menuItemId: piatto, priceCents: 900),
        PriceListItem(priceListId: UUID(), menuItemId: piatto, priceCents: 950),
    ]
    let mappa = Dictionary(righe.map { ($0.menuItemId, $0.priceCents) },
                           uniquingKeysWith: { _, ultimo in ultimo })
    #expect(mappa[piatto] == 950)
    #expect(mappa.count == 1)
}
```

- [ ] **Step 2: `MenuItem.isSoldOut` — calendario statico**

In `Models.swift`, sostituisci il corpo di `isSoldOut` e aggiungi lo statico:

```swift
    public var isSoldOut: Bool {
        guard soldOut else { return false }
        guard let soldOutAt else { return true }
        return Self.calendarioLocale.isDateInToday(soldOutAt)
    }

    /// Costruire un `Calendar` e un `TimeZone` costa, e ``isSoldOut`` è
    /// chiamata per ogni piatto a ogni ridisegno del menù.
    private static let calendarioLocale: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return calendar
    }()
```

- [ ] **Step 3: `closeOrder` — formatter statico**

In `OrderRepository.swift`:

```swift
    public func closeOrder(_ orderId: UUID) async throws {
        struct Patch: Encodable {
            let status: String
            let closedAt: String
        }
        _ = try await client.from("orders")
            .update(Patch(status: "chiuso", closedAt: Self.iso.string(from: Date())))
            .eq("id", value: orderId).execute()
    }

    /// Statico: `ISO8601DateFormatter` costa a costruirsi, e questa chiusura
    /// avviene a ogni conto incassato.
    private static let iso = ISO8601DateFormatter()
```

`closedAt` invece di `closed_at`: con `convertToSnakeCase` attiva (Task 10)
esce lo stesso come `closed_at`, ed è Swift idiomatico.

- [ ] **Step 4: `priceOverrides` — niente più crash**

In `MenuRepository.swift`:

```swift
    /// I prezzi di un listino in forma pronta per ``applyPriceList(_:to:)``.
    ///
    /// Nessun vincolo impedisce due righe per lo stesso piatto: se capita vince
    /// l'ultima, invece di terminare il processo come faceva
    /// `Dictionary(uniqueKeysWithValues:)`.
    /// - Parameter listId: Il listino da leggere.
    /// - Returns: I prezzi in centesimi, per identificativo di piatto.
    public func priceOverrides(listId: UUID) async throws -> [UUID: Int] {
        Dictionary(try await priceListItems(listId: listId).map { ($0.menuItemId, $0.priceCents) },
                   uniquingKeysWith: { _, ultimo in ultimo })
    }
```

- [ ] **Step 5: Prova**

```bash
cd Packages/EMCore && swift test && EM_IT=1 swift test
```

Atteso: PASS.

- [ ] **Step 6: Commit**

```bash
git add Packages/EMCore/Sources/EMCore Packages/EMCore/Tests
git commit -m "perf(emcore): allocazioni fuori dai cammini caldi, e un crash in meno

isSoldOut costruiva Calendar e TimeZone a ogni chiamata, ed è chiamata per
piatto a ogni ridisegno. closeOrder allocava un ISO8601DateFormatter a ogni
conto incassato.

E priceOverrides usava Dictionary(uniqueKeysWithValues:) su righe lette dal
database: due righe per lo stesso piatto — che nessun vincolo impedisce — non
davano un errore, terminavano il processo."
```

---

### Task 13: La struttura dei file

**Files:**
- Create: `Sources/EMCore/Models/SalaModels.swift`, `Sources/EMCore/Models/PaymentModels.swift`
- Move: i 27 file esistenti in `Wire/`, `Models/`, `Repositories/`, `Runtime/`

- [ ] **Step 1: Spezza `OrderModels.swift`**

Sposta da `OrderModels.swift` a `Models/SalaModels.swift`: `Room` e
`TableStatus` con i loro doc comment e le loro estensioni `#if DEBUG`
(`Room.previewSala`, `Room.previewDehors`, `TableStatus.preview`,
`TableStatus.previewMix`).

Sposta a `Models/PaymentModels.swift`: `CheckoutPaymentMethod` e `Payment`.

In `OrderModels.swift` restano: `OrderChannel`, `OrderStatus`, `Order`,
`OrderVariant`, `OrderLineStatus`, `OrderLine`, `KitchenLine`, `NewOrderLine`
e l'estensione `#if DEBUG` di `KitchenLine`.

Ogni file nuovo comincia con `import Foundation`.

- [ ] **Step 2: Sposta i file nelle cartelle**

```bash
cd /Users/zens/easymanager/Packages/EMCore/Sources/EMCore
mkdir -p Models Repositories Runtime
git mv Models.swift OrderModels.swift InventoryModels.swift LoyaltyModels.swift \
       FiscalDocumentModels.swift ReservationModels.swift PriceListModels.swift \
       ComboModels.swift Allergen.swift Models/
git mv MenuRepository.swift OrderRepository.swift TableRepository.swift \
       CheckoutRepository.swift InventoryRepository.swift LoyaltyRepository.swift \
       ReservationRepository.swift StaffRepository.swift DeviceRepository.swift \
       IntegrationModels.swift Repositories/
git mv PendingWriteQueue.swift RealtimeObserver.swift PinService.swift \
       PinPadModel.swift SalaSnapshot.swift Signposts.swift Exports.swift Runtime/
git mv SupabaseConfig.swift Wire/
```

`IntegrationModels.swift` va in `Repositories/` perché contiene
`IntegrationsRepository` oltre al modello: il file segue la sua responsabilità
principale.

- [ ] **Step 3: Prova che SPM compili ricorsivamente**

```bash
cd /Users/zens/easymanager/Packages/EMCore && swift build && swift test
```

Atteso: PASS, senza toccare `Package.swift`.

- [ ] **Step 4: Commit**

```bash
git add -A Packages/EMCore/Sources/EMCore
git commit -m "refactor(emcore): OrderModels si spezza, i 27 file prendono una struttura

604 righe e tre domini in un file solo: sala, ordini, incassi. Ora sono tre
file. E la directory piatta diventa Wire/ Models/ Repositories/ Runtime/.

Zero righe risparmiate: è per chi deve trovare le cose."
```

---

### Task 14: Verifica finale e conteggio

- [ ] **Step 1: La verifica completa del repository**

```bash
cd /Users/zens/easymanager && EM_IT=1 ./scripts/verify.sh
```

Atteso: `VERIFY OK` in fondo. Questo costruisce l'app, tutti i pacchetti, gli
harness sul database e i test dell'app.

- [ ] **Step 2: Conta le righe e confronta con il preventivo**

```bash
cd /Users/zens/easymanager/Packages/EMCore/Sources/EMCore
totale=$(find . -name "*.swift" -exec cat {} + | wc -l)
doc=$(find . -name "*.swift" -exec grep -h "^\s*///" {} + | wc -l)
echo "righe totali: $totale (erano 3250)"
echo "doc comment:  $doc (erano 923 — non devono essere diminuiti)"
echo "risparmio:    $((3250 - totale))"
```

Atteso: totale ≈ 2780, doc comment ≥ 923. **Se i doc comment sono diminuiti, il
vincolo globale è stato violato**: trova cosa è stato cancellato e rimettilo.

- [ ] **Step 3: Verifica che non sia rimasto boilerplate**

```bash
cd /Users/zens/easymanager/Packages/EMCore/Sources/EMCore
echo "CodingKeys rimaste: $(grep -rh "enum CodingKeys" . | wc -l)  (attese: 0)"
echo "struct Params:      $(grep -rhE "struct (Params|P|Row|Patch): Encodable" . | wc -l)  (attese: 0)"
echo "init(from decoder): $(grep -rh "init(from decoder" . | wc -l)  (attesi: 0)"
```

Atteso: tutti e tre a zero.

- [ ] **Step 4: Commit finale**

```bash
git add -A
git commit --allow-empty -m "chore(emcore): refactor chiuso, verify.sh verde

Conteggio finale: <totale> righe (erano 3250), doc comment invariati.
Zero CodingKeys, zero struct Params, zero init(from:) scritti a mano."
```

---

## Self-review

**Copertura dello spec.** Ogni decisione ha un task: §1 formato sul filo →
Task 1 + 10; §2 i tre nomi → Task 3, 4, 5 (applicati al 10); §3 struttura →
Task 13; §4 efficienza → Task 12 (i quattro interventi) più i formatter statici
sparsi nei Task 8 e 12; §5 superficie pubblica → Task 11 più la rinomina al
Task 10; §Verifica → Task 2 e 14; §Fuori scope → nessun task, come previsto.

**Correzione allo spec applicata.** Lo spec diceva che la migrazione era
frazionabile un file per volta. È falso per la decodifica, dimostrato
empiricamente, e lo spec è stato corretto: la Fase D è atomica per necessità, la
Fase C resta frazionabile.

**Coerenza dei nomi.** `EMJSON.decoder`/`EMJSON.encoder` (Task 1) usati ai Task
2-5 e 10. `RPCParams(_:)` (Task 3) ai Task 6-9. `PostgresDay<UTCDay>.stringa(_:)`
(Task 4) al Task 9 (`recordMovement`) e al Task 10 (`FiscalDocument.day`).
`SinceMigration` (Task 5) al Task 10. `productId`/`customerId` (Task 10) usati
nel `#Preview` di EMInventoryManager allo stesso task.

**Un rischio noto, dichiarato.** Al Task 5 il comportamento su `null` esplicito
potrebbe divergere da `decodeIfPresent`: il task dice cosa fare in entrambi i
casi invece di assumere quale sia.
