# ``EMFloorPlanManager``

La mappa della sala: sale, tavoli e il loro stato di occupazione.

## Overview

`EMFloorPlanManager` è la funzionalità che disegna la piantina del locale. Un
``FloorPlanModel`` tiene sale e tavoli caricati da `EMCore` (via
`TableRepository`) e li filtra per sala; ``FloorPlanView`` li mostra come una
griglia toccabile, con i tavoli colorati per stato — libero o occupato.

È il punto di partenza del servizio: da qui si sceglie un tavolo e si passa alla
presa comande.

```swift
let model = FloorPlanModel()
await model.load(using: TableRepository(client: client))

FloorPlanView(model: model) { table in
    // apri la comanda per `table`
}
```

## Topics

### Mappa della sala

- ``FloorPlanModel``
- ``FloorPlanView``
