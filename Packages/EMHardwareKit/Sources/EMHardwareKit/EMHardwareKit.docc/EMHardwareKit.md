# ``EMHardwareKit``

La fondazione hardware di EasyManager: stampa, fiscalita, pagamenti, scanner e diagnostica, indipendenti dalla marca.

## Panoramica

`EMHardwareKit` definisce il vocabolario hardware condiviso dall'app e dai driver concreti. Il package non conosce Supabase, SwiftUI o una marca specifica: espone protocolli `Sendable`, tipi valore e un actor di routing, mentre implementazioni come Epson vivono in `EMEpsonEPOS`.

I principi del package sono:

- **Capability prima della marca.** La UI chiede un dispositivo capace di stampare, incassare o leggere codici; non decide il driver.
- **Concorrenza esplicita.** ``HardwareHub`` e' un actor; i driver sono `Sendable` e le operazioni hardware sono async.
- **Fallimenti tipizzati.** ``HardwareIssue`` porta messaggi operativi e dati diagnostici senza esporre codici grezzi alla sala.
- **Readiness operativa.** ``HardwareReadiness`` verifica i requisiti di un flusso prima di avviare stampa, fiscale, POS o scanner.
- **Denaro intero.** ``Money`` mantiene gli importi in centesimi e non usa floating point.

```swift
let hub = HardwareHub()
await hub.registerPrintDevice(printer, department: "cucina")
await hub.registerFiscalDevice(fiscalDevice)

let document = PrintDocument(title: "TAVOLO 12", lines: [
    .init(text: "Carbonara", quantity: 2)
])
try await hub.print(document, department: "cucina")
```

> Important: Il package hardware non usa un default `@MainActor`. Solo adapter UI, come la fotocamera dell'app, devono isolarsi sul main actor.

## Topics

### Architettura

- <doc:ContrattiDiIntegrazione>
- <doc:ConcorrenzaEIsolamento>
- <doc:DiagnosticaHardware>
- <doc:FiscalitaEDispositivi>
- <doc:MoneyEFormati>
- <doc:DriverEpson>

### Device e routing

- ``HardwareHub``
- ``HardwareDevice``
- ``PrintDevice``
- ``FiscalDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``HardwareDeviceID``
- ``HardwareEndpoint``
- ``HardwareRole``
- ``HardwareCapability``

### Stato e diagnostica

- ``HardwareStatus``
- ``HardwareIssue``
- ``HardwareDiagnosticSnapshot``
- ``HardwareDiagnosticEntry``
- ``HardwareReadiness``
- ``HardwareReadinessEntry``
- ``HardwareReadinessRequirement``
- ``DeviceHealth``

### Documenti e pagamenti

- ``PrintDocument``
- ``FiscalReceipt``
- ``FiscalRefund``
- ``HardwareFiscalDocument``
- ``FiscalPayment``
- ``FiscalOutcome``
- ``FiscalTransmission``
- ``PaymentOutcome``
- ``PaymentMethod``
- ``Money``

### Supporto test e preview

- ``MockPrintDevice``
- ``MockFiscalDevice``
- ``MockPaymentDevice``
- ``MockScanDevice``

### English

- <doc:EMHardwareKitEnglish>
- <doc:HardwareAPIMapEnglish>
