# ``EMCheckout``

La cassa: dal conto aperto allo scontrino battuto, passando per contanti,
elettronico, buoni pasto, punti fedeltà e conti in sospeso.

## Panoramica

`EMCheckout` chiude il ciclo di un ordine. Prende un conto - le righe scelte in
sala più il coperto - lo mostra al cassiere, incassa in tutti i modi che un
locale accetta, e al saldo batte **un solo** documento fiscale sul registratore
telematico, timbrandone il numero sull'incasso.

> Important: Il pacchetto considera il documento fiscale come effetto finale del
> saldo. Registra pure pagamenti parziali e misti, ma invia alla RT un documento
> bilanciato solo quando il conto e il residuo sono coerenti.

Attorno a questo filo vivono tre idee che attraversano tutto il pacchetto:

- **Il denaro è intero.** Ogni importo è un `Money` in centesimi (da
  `EMHardwareKit`): niente virgola mobile, somme sempre esatte, resto della
  divisione alla romana sempre distribuito fino all'ultimo centesimo.
- **Un ordine, uno scontrino.** In v1 un ordine produce un documento di vendita.
  I pagamenti - anche split o misti - diventano le righe pagamento di quel
  documento, battuto al saldo.
- **La legge decide la forma del documento.** La somministrazione di alimenti è
  una prestazione di servizi: il momento impositivo IVA è il pagamento. Da qui
  nascono il *non riscosso* dei conti in sospeso e il *documento di saldo* che
  richiama lo scontrino del giorno del pasto.

## Architettura

Il cuore è ``CheckoutModel``, un `@Observable` `@MainActor` che tiene il conto,
i pagamenti e il cliente, e sa incassare, saldare e sospendere. L'interfaccia è
``CheckoutView``.

| Livello | Tipo | Responsabilità |
| --- | --- | --- |
| UI | ``CheckoutView`` | Compone le sezioni di cassa e avvia il caricamento in `.task`. |
| Stato | ``CheckoutModel`` | Coordina ordine, pagamenti, loyalty, RT e POS. |
| Dominio | ``Bill`` e `Money` | Mantiene importi interi e totali ripetibili. |
| Fiscale | ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` | Produce solo documenti coerenti con conto, pagamenti e non riscosso. |

``CheckoutConfiguration`` permette di dichiarare lo scenario operativo con
``CheckoutScenario``. Un ristorante espone sospesi e coperti; quick service e
retail ricevono invece capability e readiness coerenti con vendite da chiudere
subito.

Per flow guidati e shortcut operative, `CheckoutModel.recommendedAction` e
`checkoutRecommendedAction(for:redeemablePoints:scenario:paymentPolicy:lastFiscalEmission:completionPreference:)`
ordinano pagamento, saldo, sospensione e recovery in una raccomandazione primaria
riusabile.

Le superfici custom che vogliono proporre solo gli incassi disponibili possono
leggere ``CheckoutCapabilities/availablePaymentMethods`` invece di duplicare le
regole di abilitazione di contanti, POS e buoni pasto.

Per esperienze da banco o piccoli negozi, `CheckoutModel.tenderSuggestions(for:)`
e `checkoutTenderSuggestions(method:outstanding:policy:cashRoundings:)` generano
pulsanti rapidi di incasso coerenti con policy, resto e importo residuo.

Quando una superficie deve leggere tutto lo stato operativo in modo coerente,
`CheckoutModel.operationalSnapshot` e
`checkoutOperationalSnapshot(for:redeemablePoints:scenario:paymentPolicy:lastFiscalEmission:lastChangeDue:completionPreference:)`
aggregano capability, readiness, cassa, recovery e raccomandazione.

Quando qualcosa fallisce, ``CheckoutModel/repairSuggestions`` e
``checkoutRepairSuggestions(for:availableMethods:)`` trasformano errori e blocchi in azioni di
recupero tipizzate, distinguendo quelle sicure da ritentare automaticamente da
quelle che richiedono operatore.

``CheckoutOrchestrationPolicy`` rende configurabile la priorità del flow e
l'auto-repair sicuro, così piccoli negozi, banco veloce e ristoranti possono
riusare lo stesso modello con comportamenti diversi.

```swift, showLineNumbers, highlight=[1, 9]
let model = CheckoutModel(
    client: client,
    orderId: order.id,
    staffId: staff.id,
    fiscal: fiscalRegister,
    terminal: posTerminal
)
await model.load()

await model.takeCash(model.outstanding)
try await model.settle()
```

> Note: Il costruttore di ``CheckoutModel`` non legge dal database. Il primo stato
> utile arriva dopo ``CheckoutModel/load()``; questo rende il modello costruibile
> anche da preview, test e flussi personalizzati.

## Provare la cassa senza niente di vero

Il prodotto `EMCheckoutTesting` porta i doppi deterministici: una cassa in
memoria che risponde davvero — `InMemoryCheckoutStore` — le fixture di conto, e
registratore fiscale, POS e lettore che non contattano nulla.

Non è un trait: si linka, come qualunque libreria. Con quello, ``CheckoutView``
e ``CheckoutModel`` girano interi in una preview o in un test, invece di una
schermata dimostrativa che gli somiglia.

```swift, nocopy
let store = InMemoryCheckoutStore(fixture: .openTable, orderID: id)
let model = CheckoutModel(
    orderId: id, staffId: nil,
    orders: store, checkout: store, loyalty: store,
    fiscal: MockCheckoutFiscalDevice(), terminal: MockCheckoutPaymentDevice()
)
```

> Warning: Le fixture sono esempi di UI e documentazione. Non usarle come fonte
> per seed di produzione o test di persistenza: gli identificativi e le date sono
> intenzionalmente stabili per rendere ripetibili screenshot e DocC.

## Da dove iniziare

Parti da <doc:IlCicloDelConto> se stai integrando il pacchetto nell'app, poi
leggi <doc:ContrattiDiIntegrazione> prima di toccare persistenza o dispositivi
fiscali. Se preferisci l'inglese, inizia da <doc:EMCheckoutEnglish>.

## Superficie opzionale

Un solo trait SwiftPM aggiunge API che il pacchetto **non** espone di default. I
tipi qui sotto sono scritti come codice e non come link: dietro `#if` non
esistono nella build predefinita, e un link simbolo non si risolverebbe.

- `FiscalDiagnostics`: aggiunge `FiscalReceiptDiagnostics` e `diagnostics(for:)`
  per controllare i documenti fiscali.

I doppi deterministici erano due trait — `MockHardware` e `PreviewSupport` — e
adesso sono il prodotto `EMCheckoutTesting`. La differenza non è di forma: un
trait spento fa **sparire** il codice, quindi una suite che lo verifica non
fallisce, si volatilizza. Un prodotto o lo si linka o non compila.

I suoi tipi — `InMemoryCheckoutStore`, `CheckoutPreviewFixture`,
`MockCheckoutFiscalDevice`, `MockCheckoutPaymentDevice`, `MockCheckoutScanDevice`
— vivono in un altro modulo, quindi anche loro si citano come codice: un link
simbolo fra moduli DocC non lo risolve.

Prima di pubblicare una versione, verifica che la superficie opzionale dichiarata
nel manifesto resti quella attesa:

```sh, nocopy
swift package show-traits --package-path Packages/EMCheckout
```

> Important: i trait sono disabilitati per default, e il codice dietro `#if` non
> viene compilato. Una suite di test che lo verifica non fallisce: **sparisce**.
> Esegui `swift test --enable-all-traits` — è quello che fa `scripts/verify.sh`.

## Topics

### Percorso guidato

- <doc:IncassareUnConto>

### Architettura e contratti

- <doc:IlCicloDelConto>
- <doc:ContrattiDiIntegrazione>
- <doc:APIConvalidateEAPIPermissive>

### Operazioni di cassa

- <doc:DividereIlConto>
- <doc:SospesiEDocumentoDiSaldo>
- <doc:ScontoEMancia>

### Fiscalità e diagnostica

- <doc:FiscalitaEReparti>
- <doc:DiagnosticaFiscale>

### Documentazione in inglese

- <doc:EMCheckoutEnglish>
- <doc:CheckoutAPIMapEnglish>

### Il modello e l'interfaccia

- ``CheckoutModel``
- ``CheckoutSession``
- ``CheckoutConfiguration``
- ``CheckoutScenario``
- ``CheckoutPhase``
- ``CheckoutOperation``
- ``CheckoutCommand``
- ``CheckoutEvent``
- ``CheckoutCapabilities``
- ``CheckoutBlocker``
- ``CheckoutIntent``
- ``CheckoutReadiness``
- ``CheckoutFiscalPreview``
- ``CheckoutRecoveryAction``
- ``CheckoutPaymentPolicy``
- ``CheckoutPaymentQuote``
- ``CheckoutOrchestrationPolicy``
- ``CheckoutRegisterSummary``
- ``CheckoutCompletionPreference``
- ``CheckoutActionResult``
- ``FiscalEmissionResult``
- ``CheckoutView``
- ``CheckoutCustomerDisplayView``

### Aprire il conto e agganciare il cliente

- ``CheckoutModel/load()``
- ``CheckoutModel/attachCustomer(_:)``
- ``CheckoutModel/attachCard(_:)``
- ``CheckoutModel/redeemablePoints``

### Incassare

- ``CheckoutModel/takeCash(_:)``
- ``CheckoutModel/takeRemainingCash(tendered:)``
- ``CheckoutModel/takeElectronic(_:manualReference:)``
- ``CheckoutModel/takeRemainingElectronic(manualReference:)``
- ``CheckoutModel/takeVoucher(value:count:)``
- ``CheckoutModel/redeem(points:)``
- ``CheckoutModel/voidLastPayment()``

### Sconto e mancia

Due rettifiche che il cassiere fa con lo stesso gesto e che davanti al fisco sono
opposte. Lo **sconto** e' un minor corrispettivo: abbatte l'imponibile, si
ripartisce fra i reparti IVA in proporzione a quanto ciascuno pesa sul conto, e
compare sul documento commerciale. La **mancia** non e' un corrispettivo: non e'
il prezzo di niente, non genera IVA, non entra fra i pagamenti dell'ordine e non
compare sul documento — ma e' reddito di chi la riceve, quindi viene attribuita a
una persona e congelata al momento dell'incasso.

- ``CheckoutModel/applyDiscount(_:reason:)``
- ``CheckoutModel/maximumApplicableDiscount``
- ``CheckoutModel/recordTip(_:)``
- ``CheckoutModel/supportsCashierAdjustments``

### Chiudere il conto

- ``CheckoutModel/settle()``
- ``CheckoutModel/suspend()``
- ``CheckoutModel/previewSettlementReceipt()``
- ``CheckoutModel/previewSuspensionReceipt()``
- ``CheckoutModel/courtesyBill``

### Leggere lo stato della cassa

- ``CheckoutModel/session``
- ``CheckoutModel/outstanding``
- ``CheckoutModel/capabilities``
- ``CheckoutModel/settlementReadiness``
- ``CheckoutModel/suspensionReadiness``
- ``CheckoutModel/registerSummary``
- ``CheckoutModel/recoveryActions``
- ``CheckoutModel/emittedFiscalKinds``
- ``CheckoutModel/canVoidLastPayment``
- ``CheckoutModel/allowsLocalCheckoutActions``

### Osservare i cambiamenti

- ``CheckoutModel/sessions``
- ``CheckoutModel/capabilityChanges``
- ``CheckoutModel/events``

### Riparazione sicura

- ``CheckoutRepairSuggestion``
- ``CheckoutRepairOutcome``
- ``checkoutRepairSuggestions(for:availableMethods:)``
- ``CheckoutModel/repairSuggestions``
- ``CheckoutModel/safeRepairSuggestions``
- ``CheckoutModel/attemptSafeRepairs()``
- ``CheckoutModel/attemptRepair(_:)``

### Strumenti operatore

- ``CheckoutCourtesyBill``

### Integrazione applicativa

- ``CheckoutBillData``
- ``CheckoutDataFailure``
- ``CheckoutFiscalEmitter``
- ``CheckoutFiscalIssuer``
- ``CheckoutDeviceIssuer``
- ``CheckoutStoreCapabilities``
- ``CheckoutPaymentIntake``
- ``CheckoutFiscalRecord``
- ``CheckoutTransmissionOutcome``
- ``CheckoutPaymentDataStore/storeCapabilities``
- ``CheckoutPaymentReversalDataStore/storeCapabilities``
- ``CheckoutCashierAdjustmentDataStore/storeCapabilities``
- ``CheckoutOrderDataStore``
- ``CheckoutPaymentDataStore``
- ``CheckoutPaymentReversalDataStore``
- ``CheckoutCashierAdjustmentDataStore``
- ``CheckoutLoyaltyDataStore``
- ``EMCoreCheckoutOrderData``
- ``EMCoreCheckoutPaymentData``
- ``EMCoreCheckoutLoyaltyData``
- ``CheckoutStores``
- ``CheckoutStores/emCore(orders:ledger:loyalty:)``
- ``CheckoutStores/model(orderID:staffID:fiscal:terminal:configuration:)``

### Il conto

- ``Bill``
- ``BillItem``
- ``ValidatedBill``
- ``BillValidationError``
- ``outstanding(total:payments:)``
- ``subtotal(of:in:)``

### Dividere il conto

- ``splitEqually(_:ways:)``
- ``validatedSplitEqually(_:ways:)``
- ``splitByConsumption(_:parts:)``

### Pagamenti e buoni pasto

- ``voucherAmount(value:count:outstanding:)``
- ``validatePaymentRecording(method:amount:outstanding:)``
- ``quotePayment(method:tendered:outstanding:policy:)``
- ``checkoutRegisterSummary(for:lastChangeDue:)``
- ``settlementFiscalDocumentKind(isSuspended:)``

### Il documento fiscale

- ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``FiscalProfile``
- ``FiscalDepartmentMap``
- ``FiscalReceiptValidationError``
- ``fiscalDepartment(forVat:profile:)``
- ``fiscalMethod(_:)``

### Errori

- ``CheckoutError``
- ``CheckoutFailure``
- ``CheckoutInputError``
