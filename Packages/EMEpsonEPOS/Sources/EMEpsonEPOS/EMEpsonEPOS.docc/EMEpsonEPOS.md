# ``EMEpsonEPOS``

I driver Epson per stampanti termiche e registratori telematici, sopra i protocolli di `EMHardwareKit`.

## Overview

Questo package è l'unico punto in cui l'app conosce la marca Epson. Fornisce due
driver concreti — ``EpsonPrintDevice`` per le comande e ``EpsonFiscalDevice``
per gli scontrini fiscali — che implementano `PrintDevice` (in `EMHardwareKit`) e
`FiscalDevice` (in `EMFiscalIT`). Tutto il resto dell'app resta cieco al modello:
per cambiare marca basta un nuovo package come questo.

I driver parlano i due dialetti HTTP di Epson, **ePOS-Print** (serie TM) e
**Fiscal ePOS-Print** (serie FP). I documenti si costruiscono a stringa con
``EPOSPrintXML`` e ``FiscalXML`` — piccoli e piatti, non giustificano una
libreria XML — e le risposte passano da ``EPOSResponse``, che mappa i codici del
dispositivo sui casi di `HardwareIssue`.

```swift
let printer = EpsonPrintDevice(host: "192.168.1.50")
try await printer.print(job)          // ePOS-Print

let rt = EpsonFiscalDevice(host: "192.168.1.60")
let outcome = try await rt.receipt(scontrino)   // Fiscal ePOS-Print
```

## Stato osservato, non dichiarato

Entrambi i driver implementano `status()`, che è un requisito di `HardwareDevice`
senza default. Prima esponevano un `checkHealth()` che, attraverso
`any PrintDevice`, non veniva **mai** eseguito: il dispatch statico del metodo di
estensione mandava al default del protocollo, che rispondeva `.ready` a chiunque.
Il pannello dispositivi ha riportato «Pronto» per ogni stampante del locale senza
mandare un pacchetto.

L'identificativo lo derivano dall'**host** e non dal nome del tipo, altrimenti due
stampanti in due reparti risponderebbero lo stesso `HardwareDeviceID` — e con la
corsia seriale dell'hub quella collisione sarebbe uno stallo fra cucina e bar.

### Il dialetto come profilo

Codici di pagamento, operatore e testi dei richiami non sono più cablati nel driver: ``EpsonFiscalDevice`` riceve un profilo di `EMFiscalIT`, e quello delle FP (`FiscalDeviceProfile.epsonFP`) è il default. Tarare un indice di pagamento diverso sulla RT del locale è cambiare un valore, non il driver.

## Topics

### Approfondimenti

- <doc:DriverEpson>

### Driver

- ``EpsonPrintDevice``
- ``EpsonFiscalDevice``

### Serializzazione XML

- ``EPOSPrintXML``
- ``FiscalXML``
- ``EPOSResponse``
