# ``EMOrderTaking``

La presa comanda: dalla bozza in sala all'invio idempotente e alla stampa per reparto.

## Overview

`EMOrderTaking` è la funzionalità centrale del servizio. Riunisce tre momenti:

- **La bozza** — ``OrderDraft`` accumula i piatti scelti, ne somma il totale in
  `Money` (di `EMHardwareKit`) con controlli di overflow e fonde le righe
  identiche.
- **L'invio** — ``OrderSubmissionService`` salva la comanda in modo idempotente
  e stampa le comande di reparto; se una stampa fallisce, l'ordine resta valido
  e i reparti mancati tornano pronti per la ristampa.
- **La stampa** — ``OrderPrintBuilder`` trasforma le righe salvate in un
  `PrintJob` per reparto, raggruppato per portata.

L'interfaccia è ``OrderTakingView``. Il filo conduttore è la sicurezza contro i
doppioni: una submission ha un'identità stabile, così un reinvio dopo una
risposta persa non crea una seconda comanda.

## Topics

### Bozza

- ``OrderDraft``

### Invio

- ``OrderSubmissionService``
- ``OrderSubmissionDependencies``
- ``OrderSubmissionOutcome``
- ``OrderSubmissionError``
- ``OrderPrintFailure``

### Stampa

- ``OrderPrintBuilder``

### Interfaccia

- ``OrderTakingView``
