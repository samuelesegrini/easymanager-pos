# ``EMEpsonEPOS``

I driver Epson per stampanti termiche e registratori telematici, sopra i protocolli di `EMHardwareKit`.

## Overview

Questo package è l'unico punto in cui l'app conosce la marca Epson. Fornisce due
driver concreti — ``EpsonReceiptPrinter`` per le comande e ``EpsonFiscalRegister``
per gli scontrini fiscali — che implementano `ReceiptPrinter` e `FiscalRegister`
(nel pacchetto `EMHardwareKit`). Tutto il resto dell'app resta cieco al modello:
per cambiare marca basta un nuovo package come questo.

I driver parlano i due dialetti HTTP di Epson, **ePOS-Print** (serie TM) e
**Fiscal ePOS-Print** (serie FP). I documenti si costruiscono a stringa con
``EPOSPrintXML`` e ``FiscalXML`` — piccoli e piatti, non giustificano una
libreria XML — e le risposte passano da ``EPOSResponse``, che mappa i codici del
dispositivo sui casi di `HardwareError`.

```swift
let printer = EpsonReceiptPrinter(host: "192.168.1.50")
try await printer.print(job)          // ePOS-Print

let rt = EpsonFiscalRegister(host: "192.168.1.60")
let outcome = try await rt.receipt(scontrino)   // Fiscal ePOS-Print
```

## Topics

### Driver

- ``EpsonReceiptPrinter``
- ``EpsonFiscalRegister``

### Serializzazione XML

- ``EPOSPrintXML``
- ``FiscalXML``
- ``EPOSResponse``
