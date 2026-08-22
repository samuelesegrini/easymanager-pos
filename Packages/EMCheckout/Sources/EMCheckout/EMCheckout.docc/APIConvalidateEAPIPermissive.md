# API Convalidate e API Permissive

`EMCheckout` conserva alcune API permissive per compatibilità con i flussi
esistenti, ma il codice nuovo dovrebbe entrare dalla strada convalidata.

## Panoramica

Il pacchetto distingue fra API che costruiscono valori velocemente e API che
validano gli invarianti di cassa. Le prime sono utili quando stai trasformando
dati già controllati; le seconde sono il percorso da usare quando l'input arriva
da UI, intent, import o rete.

> Important: Nel codice applicativo preferisci sempre le API convalidate. Le API
> permissive non correggono dati incoerenti e non devono essere usate come scorciatoia
> per chiudere un conto problematico.

## Mappa rapida

| Area | API permissiva | API convalidata o gate consigliato |
| --- | --- | --- |
| Conto | ``Bill/init(lines:covers:coverChargeCents:discountCents:)`` | ``Bill/validated()`` o ``Bill/validate()`` |
| Split | ``splitEqually(_:ways:)`` | ``validatedSplitEqually(_:ways:)`` |
| Pagamenti | Chiamata diretta al repository | ``validatePaymentRecording(method:amount:outstanding:)`` o ``CheckoutModel`` |
| Documento fiscale | ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` | ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` |

## Conti

`Bill` resta costruibile dai dati importati dal server:

```swift, showLineNumbers
let bill = Bill(lines: lines, covers: order.covers, coverChargeCents: order.coverChargeCents)
```

Questo inizializzatore non corregge dati incoerenti. Dopo l'importazione, chiama
``Bill/validate()`` o usa ``Bill/validated()`` per ottenere un ``ValidatedBill``:

```swift, showLineNumbers
let bill = Bill(lines: lines, covers: order.covers, coverChargeCents: order.coverChargeCents)
let validated = try bill.validated()
```

La validazione rifiuta coperti negativi, coperto negativo, quantità nulle o
negative, prezzi unitari negativi e aliquote negative con errori tipizzati:
``BillValidationError`` dentro ``CheckoutInputError/invalidBill(_:)``.

> Warning: Non validare solo le righe. Il coperto è parte del contratto del conto
> e può rendere incoerente un documento anche quando tutte le righe sembrano sane.

## Split

``splitEqually(_:ways:)`` è la variante veloce e permissiva per input già
controllato. Se il numero di quote arriva dalla UI, da un import o da un intent,
usa ``validatedSplitEqually(_:ways:)``:

```swift, showLineNumbers
let quote = try validatedSplitEqually(model.outstanding, ways: requestedWays)
```

Così `0` e valori negativi diventano ``CheckoutInputError/invalidSplitWays(_:)``
invece di fermare il processo con una precondizione.

> Note: La divisione assegna i centesimi di resto alle prime quote. Questo rende
> la somma deterministica e impedisce residui nascosti.

## Pagamenti

Prima di registrare un pagamento diretto, ``validatePaymentRecording(method:amount:outstanding:)``
verifica che l'importo sia positivo e non superi il residuo. Contanti e POS non
danno resto attraverso la registrazione del pagamento: un pagamento in eccesso è
``CheckoutFailure/overpayment(method:amount:outstanding:)``.

I buoni pasto sono l'eccezione intenzionale: passano da
``voucherAmount(value:count:outstanding:)``, che assorbe solo il residuo e scarta
l'eccedenza perché il resto non si restituisce.

> Tip: Per una nuova UI di incasso usa direttamente ``CheckoutModel``. Il modello
> applica la validazione, aggiorna i pagamenti e mantiene ``CheckoutModel/lastFailure``
> allineato al messaggio da mostrare.

## Documento Fiscale

``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)`` costruisce
il documento, ma non verifica che pagamenti e non riscosso pareggino il totale.
Per codice applicativo e integrazioni usa
``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``:

```swift, showLineNumbers
let receipt = try buildBalancedFiscalReceipt(
    bill: bill,
    payments: payments,
    unpaid: outstanding
)
```

Se il documento non pareggia il conto, l'errore è
``FiscalReceiptValidationError/unbalancedReceipt(expected:actual:)``.

> Warning: La variante permissiva è intenzionale per test e diagnostica, non per
> inviare documenti alla RT. Un documento sbilanciato deve fermarsi prima del
> dispositivo fiscale.

## Configurazione Fiscale

Il profilo predefinito è ``FiscalProfile/italianRestaurant``. Locali con reparti
RT diversi devono passare un ``FiscalProfile`` esplicito invece di affidarsi alla
mappa predefinita.

> Note: La configurazione fiscale appartiene alla sede o alla postazione. Tienila
> fuori dalle view e passala al punto in cui costruisci il documento.

## Topics

### Conti

- ``Bill``
- ``ValidatedBill``
- ``BillValidationError``

### Split e pagamenti

- ``validatedSplitEqually(_:ways:)``
- ``validatePaymentRecording(method:amount:outstanding:)``
- ``voucherAmount(value:count:outstanding:)``

### Documento fiscale

- ``buildFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``buildBalancedFiscalReceipt(bill:payments:unpaid:reference:fiscalProfile:)``
- ``FiscalProfile``
- ``FiscalReceiptValidationError``
