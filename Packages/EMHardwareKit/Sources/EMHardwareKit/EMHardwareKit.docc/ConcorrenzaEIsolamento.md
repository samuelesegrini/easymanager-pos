# Concorrenza e isolamento

Come il package usa Swift concurrency senza bloccare la UI.

## Panoramica

`EMHardwareKit` non e' isolato al main actor. I driver fanno I/O, parsing e retry in funzioni `async`; ``HardwareHub`` serializza solo la configurazione e crea snapshot prima di interrogare i dispositivi in parallelo.

> Important: Usa `@MainActor` solo negli adapter che toccano framework UI, per esempio uno scanner basato su VisionKit.

## Regole

- I protocolli hardware sono `Sendable`.
- Il routing condiviso vive in ``HardwareHub``.
- Gli health check usano task group strutturati.
- I modelli valore sono immutabili o mutati solo dal chiamante che li possiede.

## Topics

- ``HardwareDevice``
- ``PrintDevice``
- ``FiscalDevice``
- ``PaymentDevice``
- ``ScanDevice``
- ``HardwareHub``
