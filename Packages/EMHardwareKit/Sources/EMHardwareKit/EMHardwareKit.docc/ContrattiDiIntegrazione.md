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

I ruoli e le capability sono struct, non enum: un pacchetto driver ne dichiara di propri senza toccare questo modulo, ed è così che `EMFiscalIT` aggiunge i registratori telematici.

```swift
public extension HardwareRole {
    static let scale = HardwareRole("scale")
}

public extension HardwareHub {
    func weigh() async throws -> Int {
        let device: any ScaleDevice = try device(role: .scale)
        // Attraverso la corsia, non chiamando il driver: l'accessore lo
        // restituisce *fuori* dalla serializzazione.
        return try await onLane(device.id) { try await device.weigh() }
    }
}
```

> Important: Chi prende un driver con un accessore e lo usa direttamente salta la corsia seriale. Passa da ``HardwareHub/onLane(_:_:)``.

## Errori

I driver traducono errori di rete, protocollo e stato fisico in ``HardwareIssue``. La UI mostra ``HardwareIssue/displayMessage``; log e diagnostica conservano il caso tipizzato.

## Topics

- ``HardwareHub``
- ``HardwareIssue``
- ``HardwareCapability``
- ``HardwareDiagnosticSnapshot``
- ``HardwareRole``
