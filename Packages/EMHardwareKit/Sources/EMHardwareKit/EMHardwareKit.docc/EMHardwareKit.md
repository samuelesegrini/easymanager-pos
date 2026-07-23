# ``EMHardwareKit``

Le astrazioni hardware del gestionale: stampanti, registratori fiscali e terminali di pagamento, indipendenti dalla marca.

## Overview

`EMHardwareKit` definisce *cosa* sa fare un dispositivo, non *come* lo fa. Il
resto dell'app parla soltanto di questi protocolli e di questi tipi valore; le
implementazioni concrete di una marca — per esempio Epson nel pacchetto
`EMEpsonEPOS` — vivono altrove. Aggiungere un nuovo modello di stampante non tocca
né la sala né la cassa: basta una nuova conformità a ``ReceiptPrinter``.

Tre principi attraversano il package:

- **Il denaro è intero.** Ogni importo è un ``Money`` in centesimi: niente
  virgola mobile, somme sempre esatte.
- **Nessun fallimento muto.** Ogni driver traduce i suoi errori in un
  ``HardwareError``, che porta con sé un messaggio pronto per la sala
  (``HardwareError/displayMessage``).
- **Un unico punto di smistamento.** ``HardwareRegistry`` tiene i driver attivi
  e risponde alla domanda «chi stampa questo reparto?».

```swift
let registry = HardwareRegistry()
await registry.registerPrinter(printer, department: "cucina")

let job = PrintJob(title: "TAVOLO 12", lines: [
    .init(text: "Carbonara", quantity: 2)
])
try await registry.receiptPrinter(department: "cucina").print(job)
```

## Topics

### Valori monetari

- ``Money``

### Documenti di stampa

- ``PrintJob``

### Documenti fiscali

- ``FiscalReceipt``
- ``FiscalOutcome``
- ``PaymentMethod``

### Driver dei dispositivi

- ``ReceiptPrinter``
- ``FiscalRegister``
- ``PaymentTerminal``
- ``BarcodeSource``

### Registro e stato

- ``HardwareRegistry``
- ``DeviceHealth``

### Errori ed esiti

- ``HardwareError``
- ``PaymentOutcome``
