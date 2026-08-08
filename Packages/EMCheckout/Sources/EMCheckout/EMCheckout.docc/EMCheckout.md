# ``EMCheckout``

La cassa: dal conto aperto allo scontrino battuto, passando per contanti,
elettronico, buoni pasto, punti fedeltà e conti in sospeso.

## Panoramica

`EMCheckout` chiude il ciclo di un ordine. Prende un conto - le righe scelte in
sala più il coperto - lo mostra al cassiere, incassa in tutti i modi che un
locale accetta, e al saldo batte **un solo** documento fiscale sul registratore
telematico, timbrandone il numero sull'incasso.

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

Il cuore è ``CheckoutModel``, un `@Observable` `@MainActor` che tiene il conto,
i pagamenti e il cliente, e sa incassare, saldare e sospendere. L'interfaccia è
``CheckoutView``.

```swift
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

## Da dove iniziare

Parti da <doc:IlCicloDelConto> se stai integrando il pacchetto nell'app, poi
leggi <doc:ContrattiDiIntegrazione> prima di toccare persistenza o dispositivi
fiscali. Se preferisci l'inglese, inizia da <doc:EMCheckoutEnglish>.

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

### Fiscalità e diagnostica

- <doc:FiscalitaEReparti>
- <doc:DiagnosticaFiscale>

### Supporto opzionale

- `FiscalDiagnostics`: espone riepiloghi diagnostici sui documenti fiscali.
- `MockHardware`: espone doppi deterministici di RT, POS e lettore barcode.
- `PreviewSupport`: espone fixture e una schermata dimostrativa senza Supabase.

### Documentazione in inglese

- <doc:EMCheckoutEnglish>
- <doc:CheckoutAPIMapEnglish>

### Il modello e l'interfaccia

- ``CheckoutModel``
- ``CheckoutSession``
- ``CheckoutView``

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
