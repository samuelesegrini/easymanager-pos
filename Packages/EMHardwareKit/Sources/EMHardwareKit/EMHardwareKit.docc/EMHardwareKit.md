# ``EMHardwareKit``

I contratti dei dispositivi di un locale — stampa, pagamenti, scanner, display cliente — più il routing, la serializzazione e la diagnostica. Indipendente dalla marca.

## Panoramica

`EMHardwareKit` definisce il vocabolario hardware condiviso dall'app e dai driver concreti. Il package non conosce Supabase, SwiftUI né una marca specifica: espone protocolli `Sendable`, tipi valore e un actor di routing, mentre implementazioni come Epson vivono in `EMEpsonEPOS`.

I principi del package sono:

- **Capability prima della marca.** La UI chiede un dispositivo capace di stampare, incassare o leggere codici; non decide il driver.
- **Nessun default su un'osservazione.** ``HardwareDevice/status()`` e ``HardwareDevice/id`` sono requisiti senza default. Un driver che non dichiara il proprio stato non compila, invece di risultare pronto per sempre.
- **Un comando alla volta, per dispositivo.** ``HardwareHub`` mette in fila i comandi diretti allo stesso dispositivo e lascia paralleli quelli diretti a dispositivi diversi.
- **Fallimenti tipizzati.** ``HardwareIssue`` porta messaggi operativi e dati diagnostici senza esporre codici grezzi alla sala.
- **Readiness operativa.** ``HardwareReadiness`` verifica i requisiti di un flusso prima di avviarlo.

```swift
let hub = HardwareHub()
try await hub.registerPrintDevice(printer, department: "cucina")

let document = PrintDocument(title: "TAVOLO 12", lines: [
    .init(text: "Carbonara", quantity: 2)
])
try await hub.print(document, department: "cucina")
```

> Important: Il package non usa un default `@MainActor`. Solo gli adapter UI — la fotocamera dell'app, per esempio — si isolano sul main actor.

### Cosa non c'è, e perché

**La fiscalità.** Vive in `EMFiscalIT`, che dichiara il proprio ruolo e le proprie capability estendendo ``HardwareRole`` e ``HardwareCapability``. Una stampante è una stampante ovunque; un documento commerciale è italiano.

**`Money`.** Vive in `EMMoney`, un pacchetto senza dipendenze. Quando stava qui, un modulo di fidelizzazione importava un kit hardware per fare una moltiplicazione.

**I mock.** Vivono nel prodotto `EMHardwareKitTesting`. Erano dietro un *trait* SwiftPM che non gatava niente, e finivano in ogni build di release.

**La ripetizione dei comandi.** Non c'è, ed è una scelta. Un `notReachable` dopo un POST non dice se il dispositivo ha eseguito o no: riprovare è il modo in cui si stampa due volte lo stesso documento. Chi sa cosa stava stampando decide se rifare.

## Topics

### Architettura

- <doc:ContrattiDiIntegrazione>
- <doc:ConcorrenzaEIsolamento>
- <doc:DiagnosticaHardware>

### Device e routing

- ``HardwareHub``
- ``HardwareDevice``
- ``PrintDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``CustomerDisplayDevice``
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

### Documenti e pagamenti

- ``PrintDocument``
- ``PaymentOutcome``

### English

- <doc:EMHardwareKitEnglish>
- <doc:HardwareAPIMapEnglish>
