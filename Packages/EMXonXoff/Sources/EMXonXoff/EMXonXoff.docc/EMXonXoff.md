# ``EMXonXoff``

Il driver per i registratori telematici che accettano il protocollo XON/XOFF via rete.

## Panoramica

Un motore solo e un dialetto per marca: una marca simile a una già descritta è un ``XonXoffProfile`` in più, non un driver.

```swift
let cassa = XonXoffFiscalDevice(host: "192.168.1.90", profile: .epson)
try await hub.registerFiscalDevice(cassa)
```

### Prima di usarlo

Sulle Epson e sulle EDIT va accesa la riga di fine documento. Senza, ogni scontrino finisce fra quelli da controllare a mano: il protocollo non ha altro modo di dire com'è andata. Le DTR rispondono invece a una domanda sullo stato, e il driver confronta i contatori prima e dopo. Per una Epson che ha il Fiscal ePOS-Print conviene `EMEpsonEPOS`, che riceve errori e numero completo.

### Che cosa non fa

I resi su Epson ed EDIT, perché la conferma non riporta il numero della chiusura. Sulle EDIT nemmeno sconti, lotteria e chiusura giornaliera, che la specifica pubblica non descrive. Sulle DTR il non riscosso: la specifica ne ha tre e non dice quale spetta alla ristorazione.

## Topics

### Driver

- ``XonXoffFiscalDevice``
- ``XonXoffProfile``
