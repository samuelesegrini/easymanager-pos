# Diagnostica hardware

Snapshot, readiness e messaggi operativi per capire lo stato delle periferiche.

## Panoramica

La diagnostica non deve fermarsi al primo dispositivo rotto. ``HardwareHub/diagnosticSnapshot(refreshing:)`` interroga i dispositivi registrati e restituisce una lista di ``HardwareDiagnosticEntry`` con ruolo, capability, endpoint e stato.

```swift
let snapshot = await hub.diagnosticSnapshot()
if snapshot.hasFailures {
    // Apri pannello admin o procedura di supporto.
}
```

La readiness risponde a una domanda piu' operativa: «posso avviare questo flusso?». Una vendita al banco, per esempio, chiede la stampante del reparto e il terminale di pagamento prima di cominciare.

```swift
let readiness = await hub.readiness(for: [
    .printDocument(department: "cucina"),
    .electronicPayment,
])

if !readiness.isReady {
    let issues = readiness.blockingIssues
}
```

## Stato

``HardwareStatus`` distingue pronto, degradato e non disponibile — tre casi, non due, perché **degradato** è uno stato vero: una stampante col coperchio aperto ha risposto, e chiamarla «non risponde» manda a controllare la rete invece del coperchio. ``HardwareIssue`` conserva la causa operativa: carta finita, coperchio aperto, dispositivo occupato, endpoint errato o risposta malformata.

Lo stato è **osservato**, non dichiarato: ``HardwareHub/status(of:refreshing:)`` interroga il dispositivo e tiene il risultato in cache per ``HardwareHub/statusCacheDuration``, perché una RT risponde in secondi e la readiness si ricalcola a ogni tocco. Un comando invalida la cache: dopo una stampa il rotolo può essere finito.

## Topics

- ``HardwareDiagnosticSnapshot``
- ``HardwareDiagnosticEntry``
- ``HardwareReadiness``
- ``HardwareReadinessEntry``
- ``HardwareReadinessRequirement``
- ``HardwareStatus``
- ``HardwareIssue``
