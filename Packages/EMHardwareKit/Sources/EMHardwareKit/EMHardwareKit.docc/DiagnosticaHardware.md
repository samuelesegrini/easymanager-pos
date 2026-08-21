# Diagnostica hardware

Snapshot, readiness e messaggi operativi per capire lo stato delle periferiche.

## Panoramica

La diagnostica non deve fermarsi al primo dispositivo rotto. ``HardwareHub/diagnosticSnapshot()`` interroga i dispositivi registrati e restituisce una lista di ``HardwareDiagnosticEntry`` con ruolo, capability, endpoint e stato.

```swift
let snapshot = await hub.diagnosticSnapshot()
if snapshot.hasFailures {
    // Apri pannello admin o procedura di supporto.
}
```

La readiness risponde a una domanda piu' operativa: "posso avviare questo flusso?". Un checkout, per esempio, puo' chiedere fiscalita e pagamento elettronico prima di iniziare l'incasso.

```swift
let readiness = await hub.readiness(for: [
    .fiscalSale,
    .electronicPayment,
])

if !readiness.isReady {
    let issues = readiness.blockingIssues
}
```

## Stato

``HardwareStatus`` distingue pronto, degradato e non disponibile. ``HardwareIssue`` conserva la causa operativa: carta finita, coperchio aperto, dispositivo occupato, endpoint errato o risposta malformata.

## Topics

- ``HardwareDiagnosticSnapshot``
- ``HardwareDiagnosticEntry``
- ``HardwareReadiness``
- ``HardwareReadinessEntry``
- ``HardwareReadinessRequirement``
- ``HardwareStatus``
- ``HardwareIssue``
- ``DeviceHealth``
