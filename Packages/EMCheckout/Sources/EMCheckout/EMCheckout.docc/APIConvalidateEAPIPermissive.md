# API Convalidate e API Permissive

`EMCheckout` conserva alcune API permissive per compatibilità con i flussi
esistenti, ma il codice nuovo dovrebbe entrare dalla strada convalidata.

## Conti

`Bill` resta costruibile dai dati importati dal server:

```swift
let bill = Bill(lines: lines, covers: order.covers, coverChargeCents: order.coverChargeCents)
```

Questo inizializzatore non corregge dati incoerenti. Dopo l'importazione, chiama
``Bill/validate()`` o usa ``Bill/validated()`` per ottenere un ``ValidatedBill``:

```swift
let bill = Bill(lines: lines, covers: order.covers, coverChargeCents: order.coverChargeCents)
let validated = try bill.validated()
```

La validazione rifiuta coperti negativi, coperto negativo, quantità nulle o
negative, prezzi unitari negativi e aliquote negative con errori tipizzati:
``BillValidationError`` dentro ``CheckoutInputError/invalidBill(_:)``.

## Split

``splitEqually(_:ways:)`` è la variante veloce e permissiva per input già
controllato. Se il numero di quote arriva dalla UI, da un import o da un intent,
usa ``validatedSplitEqually(_:ways:)``:

```swift
let quote = try validatedSplitEqually(model.outstanding, ways: requestedWays)
```

Così `0` e valori negativi diventano ``CheckoutInputError/invalidSplitWays(_:)``
invece di fermare il processo con una precondizione.

## Pagamenti

Prima di registrare un pagamento diretto, ``validatePaymentRecording(method:amount:outstanding:)``
verifica che l'importo sia positivo e non superi il residuo. Contanti e POS non
danno resto attraverso la registrazione del pagamento: un pagamento in eccesso è
``CheckoutFailure/overpayment(method:amount:outstanding:)``.

I buoni pasto sono l'eccezione intenzionale: passano da
``voucherAmount(value:count:outstanding:)``, che assorbe solo il residuo e scarta
l'eccedenza perché il resto non si restituisce.

## Documento Fiscale

``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` costruisce
il documento, ma non verifica che pagamenti e non riscosso pareggino il totale.
Per codice applicativo e integrazioni usa
``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``:

```swift
let receipt = try buildBalancedFiscalReceipt(
    bill: bill,
    payments: payments,
    unpaid: outstanding
)
```

Se il documento non pareggia il conto, l'errore è
``FiscalReceiptValidationError/unbalancedReceipt(expected:actual:)``.

## Configurazione Fiscale

Il profilo predefinito è ``FiscalProfile/italianRestaurant``. Locali con reparti
RT diversi devono passare un ``FiscalProfile`` esplicito invece di affidarsi alla
mappa predefinita.
