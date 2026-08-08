# ``EMCheckout``

La cassa: dal conto aperto allo scontrino battuto, passando per contanti,
elettronico, buoni pasto, punti fedeltà e conti in sospeso.

## Overview

`EMCheckout` chiude il ciclo di un ordine. Prende un conto — le righe scelte in
sala più il coperto — lo mostra al cassiere, incassa in tutti i modi che un
locale accetta, e al saldo batte **un solo** documento fiscale sul registratore
telematico, timbrandone il numero sull'incasso.

Attorno a questo filo vivono tre idee che attraversano tutto il package:

- **Il denaro è intero.** Ogni importo è un `Money` in centesimi (di
  `EMHardwareKit`): niente virgola mobile, somme sempre esatte, resto della
  divisione «alla romana» sempre distribuito fino all'ultimo centesimo.
- **Un ordine, uno scontrino.** In v1 un ordine produce un documento di vendita.
  I pagamenti — anche split o misti — diventano le righe pagamento di quel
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
    client: client, orderId: order.id, staffId: staff.id,
    fiscal: fiscalRegister, terminal: posTerminal)
await model.load()

await model.takeCash(model.outstanding)   // incassa tutto in contanti
try await model.settle()                  // batte lo scontrino e chiude
```

## Topics

### Iniziare

- <doc:IlCicloDelConto>
- <doc:IncassareUnConto>

### Approfondimenti

- <doc:DividereIlConto>
- <doc:SospesiEDocumentoDiSaldo>

### Il modello e l'interfaccia

- ``CheckoutModel``
- ``CheckoutView``

### Il conto

- ``Bill``
- ``BillItem``
- ``outstanding(total:payments:)``
- ``subtotal(of:in:)``

### Dividere il conto

- ``splitEqually(_:ways:)``
- ``splitByConsumption(_:parts:)``

### Buoni pasto

- ``voucherAmount(value:count:outstanding:)``

### Il documento fiscale

- ``buildFiscalReceipt(bill:payments:unpaid:reference:)``
- ``fiscalDepartment(forVat:)``
- ``fiscalMethod(_:)``

### Errori

- ``CheckoutError``
