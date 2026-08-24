# Refactor dei pacchetti — 1. EMCore

**Stato:** superato il 22 agosto 2026 da
[`2026-08-22-emcore-0.1-architecture-design.md`](2026-08-22-emcore-0.1-architecture-design.md).

Questo documento resta come traccia storica del refactor del formato wire. Le
sue decisioni di non cambiare l'interfaccia pubblica e di lasciare fuori scope
la coda offline non guidano la nuova architettura pre-1.0.

## Obiettivo

Tre requisiti, dati in quest'ordine di durezza: **meno righe** (vincolante),
più efficiente, più comprensibile e conforme alle buone pratiche.

Nessun cambiamento di comportamento. Nessun cambiamento all'API pubblica, se non
per restringerla dove il compilatore dimostra che nessuno la usava. I doc comment
non si toccano: sono il 28% del file e tagliarli farebbe scendere il numero
peggiorando esattamente ciò che il terzo requisito chiede di migliorare.

EMCore è il primo pacchetto perché lo importano gli altri sette e 109 file
dell'app: quello che si impara qui vale per tutti.

## Cosa c'è oggi

Misurato sul codice il 2026-08-06, contro `supabase-swift 2.53.0`.

| | Righe |
|---|---|
| Totale `Sources/EMCore` | 3250 |
| di cui doc comment `///` | 923 |
| di cui commenti `//` | 62 |
| di cui vuote | 273 |
| **codice effettivo** | **1992** |

Di quelle 1992, circa 550 — **il 28%** — sono lo stesso boilerplate ripetuto:

| Pattern | Occorrenze | Righe | Perché c'è |
|---|---|---|---|
| `enum CodingKeys` | 37 | 201 | mappatura camelCase ↔ snake_case scritta a mano |
| `struct Params: Encodable` con `encode(to:)` esplicito | 17 | 223 | forzare i `nil` a `null` per l'arità PostgREST |
| `func encode(to encoder:)` | 13 | 101 | idem, più la giornata fiscale di `FiscalDocument` |
| `init(from decoder:)` a mano | 3 | 79 | default per colonne arrivate con migrazioni successive |

I quattro insiemi si sovrappongono (le `Params` contengono le proprie
`CodingKeys` e il proprio `encode`), quindi il lordo non si somma.

### Il fatto che rende tutto questo eliminabile

Estratte **tutte e 56** le mappature di `CodingKeys` presenti nel pacchetto: con
**due sole eccezioni** sono *esattamente* la trasformazione snake_case.

Le eccezioni non sono conversioni ma alias per `Identifiable`. Sono due
mappature distinte, su **quattro** tipi (corretto il 2026-08-06: la prima
stesura ne contava tre, perché la ricerca che le ha estratte deduplicava le
mappature invece dei tipi):

- `case id = "customer_id"` — `CustomerPoints`, `CustomerOpenBalance`
- `case id = "product_id"` — `ProductStock`, `ShoppingItem`

Il client Supabase non imposta nessuna `keyDecodingStrategy`: verificato in
`supabase-swift/Sources/Helpers/Codable.swift`, dove `JSONDecoder.supabase()`
configura **solo** la strategia delle date, malgrado il commento di
`PostgrestClient.Configuration.jsonDecoder` prometta anche le chiavi. Quelle 37
enum stanno lì a fare a mano un lavoro che una riga di configurazione fa da sola.

### Due difetti trovati durante la lettura

**`emJSONDecoder` non è il decoder dell'app.** Definito in `Models.swift:229`,
è usato **solo** da `ModelDecodingTests`. L'app decodifica col decoder di
supabase-swift, che accetta formati di data diversi (`Date.ISO8601FormatStyle`
senza designatore di fuso, contro `ISO8601DateFormatter` con
`.withInternetDateTime`, che il fuso lo pretende). I test validano una
decodifica che in produzione non avviene.

**`MenuRepository.priceOverrides` può crashare.** Usa
`Dictionary(uniqueKeysWithValues:)` su righe lette dal database: due righe di
`price_list_items` con lo stesso `menu_item_id` — che nessun vincolo impedisce —
fanno terminare il processo invece di restituire un prezzo.

## Decisioni

### 1. Il formato sul filo si configura una volta, non 56

`SupabaseConfig.makeClient()` inietta encoder e decoder:

```swift
options: .init(db: .init(encoder: EMJSON.encoder, decoder: EMJSON.decoder), auth: …)
```

`SupabaseClientOptions.DatabaseOptions(schema:encoder:decoder:)` esiste ed è
pubblica: nessun trucco, è il punto di estensione previsto dalla libreria.

`EMJSON` è **un solo** encoder e **un solo** decoder, usati dal client *e* dai
test. Chiude il difetto di cui sopra: da qui in poi i test validano la
decodifica vera.

Le date restano quelle di supabase-swift, replicate verbatim
(`.iso8601.year().month().day().dateTimeSeparator(.standard)
.time(includingFractionalSeconds:)`, con ricaduta sulla variante senza
frazioni). Non si inventa niente su un comportamento che oggi funziona.

Delle 37 `enum CodingKeys`, 29 righe stanno dentro le `Params` e se ne vanno con
quelle (§2); le restanti 172 righe sono nei modelli e spariscono qui. Anche le
tre enum che contengono un alias spariscono per intero: l'alias si risolve
rinominando la proprietà come la colonna e aggiungendo l'identità,

```swift
public let productId: UUID
public var id: UUID { productId }
```

che è più onesto dell'alias, perché il nome Swift torna a dire quello che il
database dice.

**Correzione del 2026-08-06, dopo verifica empirica.** La prima stesura di questo
spec diceva che la migrazione era frazionabile un file per volta. **È falso per
la decodifica, ed è stato dimostrato:** `CodingKeys` esplicite e
`keyDecodingStrategy` si escludono a vicenda. Con la strategia attiva, il
decoder converte `cover_charge_cents` in `coverChargeCents` e *poi* lo cerca fra
i `rawValue` delle `CodingKeys`, che dicono `cover_charge_cents`: non lo trova e
solleva `keyNotFound`. Un modello con `CodingKeys` funziona **solo** senza
strategia; senza `CodingKeys` funziona **solo** con la strategia. Non esiste uno
stato intermedio in cui convivono.

Conseguenza sul piano: **il passaggio della strategia e la rimozione di tutte le
`CodingKeys` dei modelli sono un unico commit atomico.** È proprio per questo che
`WireFormatTests` (§Verifica, punto 1) si scrive *prima*: un cambiamento atomico
si rende sicuro con un contratto scritto in anticipo, non frazionandolo.

**Resta frazionabile la metà in scrittura:** `convertToSnakeCase` è idempotente
sulle chiavi già in snake_case — verificato: `p_table_id`, `card_code`,
`min_stock` passano invariate. Le 17 `struct Params` si convertono quindi a
`RPCParams` un repository per volta, prima del commit atomico e
indipendentemente da esso.

**Cosa le strategie non toccano, e non deve toccarle nessun altro:**

- i `rawValue` degli enum (`no_show`, `frutta_a_guscio`, `saldo_sospeso`,
  `buono_pasto`, `in_preparazione`) sono *valori*, non chiavi;
- le stringhe di `.select("external_id,received_at")` sono SQL, non chiavi Codable.

**Rischio escluso per misura:** nessuna proprietà del pacchetto ha maiuscole
consecutive (`orderID`, `docURL`), che è il caso in cui `convertToSnakeCase` non
è invertibile. Verificato con una ricerca su tutte le dichiarazioni.

### 2. Tre nomi nuovi, tutti già compilati in Swift 6 strict

Non sono idee: sono stati scritti e fatti girare prima di approvare il design.

**`RPCParams`** — sostituisce le 17 `struct Params`. I `nil` viaggiano come
`null` espliciti, che è l'unica ragione per cui quegli `encode(to:)` erano
scritti a mano: PostgREST risolve l'overload della funzione per arità, e una
chiave mancante gli fa cercare un'altra funzione.

```swift
try await client.rpc("record_payment", params: RPCParams([
    "p_order_id": orderId, "p_method": method.rawValue,
    "p_amount_cents": amountCents, "p_staff_id": staffId,
]))
```

**`@PostgresDay<Zone>`** — le colonne `date` di Postgres (`"2026-08-05"`), che il
decoder dei timestamp rifiuterebbe. Il parametro di fuso rende **visibile nel
tipo** una distinzione oggi deliberata ma sepolta in un commento dentro un
decoder scritto a mano:

- `@PostgresDay<RomeDay> var docDate` — la giornata fiscale è quella di Roma;
- `@PostgresDay<UTCDay> var expiry` — le scadenze di lotto vanno e tornano in UTC.

Verificato che produca gli **stessi istanti** di oggi: `"2026-08-05"` con
`RomeDay` dà `2026-08-04 22:00 UTC`, cioè mezzanotte a Roma. Consolida anche
`dayFormatter`, oggi definito tre volte quasi identico.

**`@SinceMigration`** — le colonne arrivate con una migrazione successiva.
Contro un database non ancora migrato la chiave manca, e il decoder sintetizzato
farebbe fallire la lettura *intera* — la mappa di sala, il conto — invece di
mostrarla senza quel dato. Sostituisce i tre `init(from decoder:)` scritti a
mano, e nomina una volta sola un concetto oggi ripetuto in prosa in tre commenti.

```swift
@SinceMigration public var readyCount: Int      // migrazione 00013
@SinceMigration public var isCounter: Bool      // migrazione 00019
```

### 3. Struttura

`OrderModels.swift` sono 604 righe che tengono tre domini distinti: la sala
(`Room`, `TableStatus`), gli ordini (`Order`, `OrderLine`, `KitchenLine`,
`NewOrderLine`, le enum di stato) e gli incassi (`CheckoutPaymentMethod`, `Payment`).
Si spezza in `SalaModels` / `OrderModels` / `PaymentModels`.

I 27 file oggi piatti in una sola directory si organizzano:

```
Sources/EMCore/
  Wire/          EMJSON, RPCParams, PostgresDay, SinceMigration, SupabaseConfig
  Models/        i modelli per dominio
  Repositories/  i repository per dominio
  Runtime/       PendingWriteQueue, RealtimeObserver, PinService, PinPadModel,
                 SalaSnapshot, Signposts, Exports
```

Zero righe risparmiate; è per il terzo requisito. SPM compila
`Sources/EMCore` ricorsivamente, quindi non serve toccare `Package.swift`.

### 4. Efficienza

Quattro interventi, tutti su codice in cammino caldo:

| Dove | Oggi | Dopo |
|---|---|---|
| `emJSONDecoder` | due `ISO8601DateFormatter` **per ogni data decodificata**: 200 righe d'ordine = 400 formatter | uno statico in `EMJSON` |
| `MenuItem.isSoldOut` | costruisce `Calendar` + `TimeZone` a ogni chiamata, ed è chiamata per piatto a ogni render SwiftUI | statici |
| `closeOrder`, `ReservationRepository.day`, `.save` | `ISO8601DateFormatter()` allocato dentro il metodo | statico |
| `MenuRepository.priceOverrides` | `Dictionary(uniqueKeysWithValues:)`, che termina il processo su chiavi duplicate | `uniquingKeysWith:` |

L'ultimo è una correzione di robustezza, non un'ottimizzazione: oggi è un crash
raggiungibile da dati validi per il database.

### 5. Superficie pubblica

Invariata per i 109 file che importano EMCore, con una sola eccezione in
restringimento: sette `init` memberwise pubblici (`FiscalDocument`,
`ExpiringLot`, `ShoppingItem`, `CustomerPoints`, `CustomerOpenBalance`,
`LoyaltySettings`, `PriceListItem`) non hanno chiamanti fuori dal pacchetto e
tornano interni — l'`init` sintetizzato da Swift basta, e sono 58 righe che
spariscono senza sostituto.

La verifica non è la ricerca testuale che li ha individuati, che è
un'euristica: è il compilatore. Se qualcosa fuori li usava, la build dei sette
pacchetti dipendenti e dell'app non passa, e si torna indietro sul singolo tipo.

`ProductStock.init` ha un chiamante esterno e la rinomina di `id` in `productId`
lo tocca: quel punto si aggiorna, non si evita.

## Il conto

| Intervento | Righe nette |
|---|---|
| 17 `struct Params` (223 righe) → `RPCParams` ai punti di chiamata | −147 |
| `enum CodingKeys` dei modelli (172 righe) → strategia sul client | −172 |
| 3 `init(from:)` + 1 `encode(to:)` → due property wrapper | −42 |
| 7 `init` memberwise senza chiamanti esterni | −58 |
| `emJSONDecoder` consolidato, formatter non più riallocati | −10 |
| righe vuote che se ne vanno con loro | −40 |
| **Totale** | **≈ −470** |

**3250 → ≈ 2780: −14% sul totale, −24% sulle 1992 righe di codice vero.**

Non si promette il −30%: con i doc comment intoccabili non c'è, e un numero
gonfiato a preventivo è peggio di un numero onesto.

## Verifica

1. `WireFormatTests.swift` decodifica un payload per ognuno dei ~20 modelli
   Codable e asserisce **ogni campo**. Deve passare **sul codice attuale**,
   prima che il refactor cominci: è il contratto.
2. I payload si **catturano dal Supabase locale** che gira (`http://127.0.0.1:54321`,
   risponde), non si scrivono a memoria. È la mitigazione dell'unico rischio che
   un test di caratterizzazione non copre da solo: un payload inventato con un
   nome di colonna sbagliato resta verde prima e dopo, e rompe la produzione.
   Dove una vista non è popolabile senza uno scenario complesso, il payload si
   scrive a mano **e si annota nel test da quale colonna del `.sql` viene**.
3. Refactor file per file. Il pacchetto compila e i test passano a ogni passo.
4. Lo stesso `WireFormatTests` deve passare **senza una modifica**. Una sua
   modifica durante il refactor è il segnale che il comportamento è cambiato.
5. `EM_IT=1 swift test` contro il Supabase locale: round-trip vero, scrittura
   inclusa.
6. `./scripts/verify.sh` — build dell'app, dei sette pacchetti dipendenti e dei
   test dell'app.

## Fuori scope

**`PendingWriteQueue` non si tocca.** Ripersiste l'intera coda su disco dopo
ogni invio riuscito: N invii = N riscritture dell'intero file. È inefficiente e
si vede. Ma persistere una volta sola a fine ciclo significa che un processo
ucciso a metà flush lascia sul disco elementi già spediti, che verranno spediti
di nuovo. Solo `submit_order` è idempotente per `submissionId`; gli altri no.
Cambiarlo è una decisione sul rischio di comande duplicate in servizio, non un
refactor, e va presa con i suoi test.

**Nessun cambiamento di comportamento** altrove. Un refactor che aggiusta anche
le funzionalità non è verificabile: se qualcosa si rompe non si sa quale metà
è stata.

**Niente macro.** Una `@PostgresRow` che generi `CodingKeys` e default taglierebbe
di più, ma aggiunge un target macro a un pacchetto da cui dipendono 109 file: si
paga in tempo di compilazione a ogni build, per sempre.

## Dopo EMCore

Gli altri pacchetti si affrontano uno per volta, con lo stesso metodo e ognuno
col suo spec. `RPCParams` e i due property wrapper vivono in EMCore e sono
pubblici: gli altri pacchetti li ereditano senza riscriverli, e il conto delle
righe risparmiate lì sarà più alto di quello di qui.
