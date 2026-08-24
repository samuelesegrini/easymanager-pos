# Contratti di integrazione

Le regole per collegare app, driver e dispositivi senza accoppiare la UI a una marca.

## Panoramica

`EMHardwareKit` e' il confine fra dominio applicativo e periferiche fisiche. I consumer devono dipendere dai protocolli del kit e ricevere driver gia' costruiti dall'app host.

> Important: Non creare driver dentro le view. La composizione vive nell'app, poi le feature ricevono ``HardwareHub`` o dispositivi specifici.

## Routing

``HardwareHub`` registra dispositivi per ruolo e, per la stampa di produzione, per reparto. La sala chiede il reparto; il driver concreto resta nascosto.

```swift
let hub = HardwareHub()
try await hub.registerPrintDevice(kitchenPrinter, department: "cucina")
try await hub.print(document, department: "cucina")
```

## Estendere il kit

I driver esterni implementano uno dei contratti pubblici e si registrano con
l'operazione corrispondente. Il consumer non estrae mai il driver dall'hub.

```swift
struct KitchenPrinter: PrintDevice {
    // id, status e print(_:) implementano il protocollo pubblico.
}

try await hub.registerPrintDevice(KitchenPrinter(), department: "cucina")
try await hub.print(document, department: "cucina")
```

``HardwareRole`` e ``HardwareCapability`` restano valori estendibili per
configurazione e diagnostica. Aggiungere una nuova *categoria operativa* al
routing richiede però una nuova operazione pubblica nel kit: è deliberato, così
la sua implementazione può garantire la corsia senza pubblicare accessori raw.

## Errori

I driver traducono errori di rete, protocollo e stato fisico in ``HardwareIssue``. La UI mostra ``HardwareIssue/displayMessage``; log e diagnostica conservano il caso tipizzato.

## Topics

- ``HardwareHub``
- ``HardwareIssue``
- ``HardwareCapability``
- ``HardwareDiagnosticSnapshot``
- ``HardwareRole``
