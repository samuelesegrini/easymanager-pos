# Contratti di integrazione

Le regole per collegare app, driver e dispositivi senza accoppiare la UI a una marca.

## Panoramica

`EMHardwareKit` e' il confine fra dominio applicativo e periferiche fisiche. I consumer devono dipendere dai protocolli del kit e ricevere driver gia' costruiti dall'app host.

> Important: Non creare driver dentro le view. La composizione vive nell'app, poi le feature ricevono ``HardwareHub`` o dispositivi specifici.

## Routing

``HardwareHub`` registra dispositivi per ruolo e, per la stampa di produzione, per reparto. La sala chiede il reparto; il driver concreto resta nascosto.

```swift
let hub = HardwareHub()
await hub.registerPrintDevice(kitchenPrinter, department: "cucina")
let printer = try await hub.printDevice(department: "cucina")
try await printer.print(document)
```

## Errori

I driver traducono errori di rete, protocollo e stato fisico in ``HardwareIssue``. La UI mostra ``HardwareIssue/displayMessage``; log e diagnostica conservano il caso tipizzato.

## Topics

- ``HardwareHub``
- ``HardwareIssue``
- ``HardwareCapability``
- ``HardwareDiagnosticSnapshot``
