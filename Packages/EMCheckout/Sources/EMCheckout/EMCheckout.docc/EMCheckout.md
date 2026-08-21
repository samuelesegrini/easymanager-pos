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

> Note: Il costruttore di ``CheckoutModel`` non legge dal database. Il primo stato
> utile arriva dopo ``CheckoutModel/load()``; questo rende il modello costruibile
> anche da preview, test e flussi personalizzati.

## Anteprime e supporto locale

Il trait SwiftPM `PreviewSupport` abilita fixture deterministiche e una schermata
dimostrativa che non contatta Supabase, POS o RT reali. Usalo per aprire la
canvas su `CheckoutPreviewSupport.swift` e verificare gli stati principali della
cassa.

> Tip: `PreviewSupport` abilita automaticamente `MockHardware`. Le preview possono
> quindi costruire un modello con RT e POS mock senza aggiungere dipendenze
> all'app host.

> Warning: Le fixture sono esempi di UI e documentazione. Non usarle come fonte
> per seed di produzione o test di persistenza: gli identificativi e le date sono
> intenzionalmente stabili per rendere ripetibili screenshot e DocC.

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
