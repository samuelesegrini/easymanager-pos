# Fiscalita e dispositivi

Come rappresentare vendite, resi, saldi sospesi e trasmissioni senza legare il dominio a una marca di registratore.

## Panoramica

`EMHardwareKit` separa il documento fiscale dal driver che lo emette. ``FiscalReceipt`` e ``FiscalRefund`` descrivono il contenuto fiscale; ``HardwareFiscalDocument`` dichiara il tipo operativo da inviare a un ``FiscalDevice``.

> Important: Un driver fiscale non deve inventare un numero documento. Se la RT non lo restituisce, il driver deve lanciare ``HardwareIssue/malformedResponse(_:)``.

## Vendite e saldi

Una vendita ordinaria usa `HardwareFiscalDocument.sale`. Il saldo di un sospeso usa `HardwareFiscalDocument.suspendedSettlement` e porta un ``FiscalReceipt/Reference`` al documento originale.

```swift
let receipt = FiscalReceipt(
    lines: [.init(description: "Margherita", quantity: 1, unitPrice: Money(cents: 800), department: 1)],
    payments: [.init(method: .contanti, amount: Money(cents: 800))]
)
let outcome = try await fiscalDevice.issue(.sale(receipt))
```

## Resi

Un reso usa ``FiscalRefund`` e deve sempre indicare numero e data del documento originale. Un dispositivo che non supporta resi risponde con ``HardwareIssue/rejected(code:message:)`` attraverso il default di ``FiscalDevice/refund(_:)``.

## Trasmissione

``FiscalOutcome/transmission`` distingue `ok`, `errore` e `sconosciuto`. `sconosciuto` e' intenzionale: significa che il dispositivo non ha dato un esito interpretabile, non che la trasmissione sia riuscita.

## Topics

- ``FiscalDevice``
- ``FiscalReceipt``
- ``FiscalRefund``
- ``HardwareFiscalDocument``
- ``FiscalPayment``
- ``FiscalOutcome``
- ``FiscalTransmission``
- ``PaymentMethod``
