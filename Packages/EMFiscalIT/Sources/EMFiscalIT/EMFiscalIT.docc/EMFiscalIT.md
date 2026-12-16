# ``EMFiscalIT``

La fiscalità **italiana** sopra i contratti di `EMHardwareKit`: documento commerciale, reso, chiusura giornaliera, trasmissione telematica.

## Panoramica

`IT` nel nome è un avviso, non un vezzo. Qui dentro c'è il documento commerciale italiano, il non riscosso, il rapporto Z e l'invio dei corrispettivi all'Agenzia delle Entrate. Chi cerca un RKSV austriaco o un NF525 francese sta guardando il pacchetto sbagliato.

Il pacchetto sta fuori da `EMHardwareKit` perché cambia quando cambia la **legge**, non quando esce una stampante nuova. Aggiunge il proprio ruolo e le proprie capability estendendo `HardwareRole` e `HardwareCapability`, che sono struct proprio per permetterlo.

```swift
try await hub.registerFiscalDevice(registratore)

let scontrino = FiscalReceipt(
    lines: [try .init(description: "Margherita", quantity: 2,
                      unitPrice: Money(cents: 800), department: 1)],
    payments: [.init(method: .contanti, amount: Money(cents: 1600))])

let esito = try await hub.receipt(scontrino)
```

### Una marca è un profilo più un trasporto

Codici di pagamento, etichette e testi dei richiami cambiano da marca a marca. ``FiscalDeviceProfile`` li tiene come dato: il driver sa *come* parlare al dispositivo, il profilo sa *cosa* dire. Un mezzo di pagamento che il profilo non prevede non si batte: il driver rifiuta invece di ripiegare su un codice a caso.

La chiusura giornaliera (``FiscalDevice/dailyClose()``) è obbligatoria per tutti; il rapporto X (``FiscalDevice/interimReport()``) no, e chi lo sa stampare lo dichiara con la capability `fiscalInterimReport`.

### Perché i nomi restano in italiano

``PaymentMethod/nonRiscosso`` e ``PaymentMethod/buonoPasto`` sono **categorie di legge**, non parole. Tradurle in `unpaid` e `mealVoucher` non le renderebbe più chiare: le renderebbe più facili da riusare dove non valgono.

### Una sessione per documento

Un documento commerciale non è un comando: è aprire, mandare le righe, mandare i pagamenti, chiudere. `withFiscalDevice(perform:)` tiene occupata la corsia del dispositivo per tutta la sequenza, così un secondo scontrino non si mescola al primo nella stessa memoria fiscale.

### Perché una riga può rifiutarsi di nascere

``FiscalReceipt/Line/init(description:quantity:unitPrice:department:)`` è `throws`. Il totale di riga era `unitPrice.cents * quantity` senza controlli, e una quantità abbastanza grande faceva terminare il processo — in cassa, col conto aperto. Il tetto non è inventato: il campo importo di una RT italiana arriva a 9.999.999,99 €, e sopra quella cifra il documento verrebbe rifiutato comunque.

## Topics

### Documenti

- ``FiscalReceipt``
- ``FiscalRefund``
- ``FiscalPayment``
- ``HardwareFiscalDocument``
- ``PaymentMethod``

### Esito

- ``FiscalOutcome``
- ``FiscalTransmission``

### Dispositivo

- ``FiscalDevice``
- ``FiscalDeviceProfile``

### Approfondimenti

- <doc:FiscalitaEDispositivi>
