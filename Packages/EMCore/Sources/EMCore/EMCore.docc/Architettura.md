# Architettura

Come sono organizzati i pacchetti di EasyManager e i principi che li attraversano.

## Overview

EasyManager è un gestionale iOS (iPhone e iPad) per un singolo ristorante:
presa comande in sala, invio alle stampanti di reparto, cassa e scontrino
fiscale. Il codice è diviso in pacchetti Swift locali con un unico obiettivo:
la logica sta nei pacchetti, testabile in isolamento, e il target applicazione
si limita a comporli.

### I pacchetti

Ogni pacchetto ha una responsabilità sola e dipende solo da ciò che gli serve:

```
                 ┌─────────────┐
                 │     App     │  composizione, zero logica
                 └──────┬──────┘
        ┌───────────────┼───────────────┬───────────────┐
        ▼               ▼               ▼               ▼
┌───────────────┐ ┌───────────┐ ┌───────────────┐ ┌─────────────────┐
│  EMOrderTaking  │ │FloorPlan  │ │ EMEpsonEPOS   │ │ EMDesignSystem  │
│  (comande)    │ │Manager    │ │ (driver Epson)│ │ (UI di sala)    │
└───┬───────┬───┘ └─────┬─────┘ └───────┬───────┘ └─────────────────┘
    │       │           │               │
    ▼       └─────┐     ▼               ▼
┌───────────┐     │ ┌───────┐   ┌───────────────┐
│  EMCore   │◄────┴─┤EMCore │   │ EMHardwareKit │
│ (dati)    │       └───────┘   │ (astrazioni)  │
└───────────┘                   └───────────────┘
```

- **`EMCore`** — modelli di dominio, repository Supabase, tempo reale, coda
  offline, PIN. Il cuore dei dati (questo pacchetto).
- **`EMHardwareKit`** — le astrazioni dei dispositivi (`ReceiptPrinter`,
  `FiscalRegister`, `PaymentTerminal`) e i tipi valore `Money`, `PrintJob`,
  `FiscalReceipt`. Non conosce nessuna marca.
- **`EMEpsonEPOS`** — le implementazioni Epson di quei protocolli. L'unico
  pacchetto che sa cos'è una stampante Epson.
- **`EMDesignSystem`** — i componenti SwiftUI «da sala»: grandi, ad alto
  contrasto, pensati per dita di fretta.
- **`EMFloorPlanManager`** — la mappa della sala e lo stato dei tavoli.
- **`EMOrderTaking`** — la bozza comanda, l'invio idempotente e la stampa per
  reparto.

Nota la direzione delle frecce: `EMHardwareKit` non dipende da `EMCore` (non
deve sapere che esiste un database) e `EMEpsonEPOS` dipende solo da
`EMHardwareKit`. Cambiare marca di stampante non tocca né la sala né i dati.

## I principi trasversali

Quattro scelte ricorrono in tutto il codice e spiegano molte firme:

- **Il denaro è intero.** Ogni importo è un `Money` (in `EMHardwareKit`) in
  centesimi. Niente virgola mobile: le somme di una comanda restano esatte, e
  la stringa si produce solo al bordo (schermo o XML del dispositivo).
- **Nessun fallimento muto.** Un dispositivo che non risponde diventa un
  `HardwareError` con un messaggio mostrabile: la sala vede sempre *cosa* è
  andato storto, non un errore vuoto.
- **Invio idempotente.** Una comanda parte con un identificativo di submission
  stabile. Se la risposta si perde su rete instabile, reinviare *non* crea un
  doppione — vedi ``OrderRepository/submitOrder(submissionId:tableId:covers:waiterId:lines:)``.
- **Resilienza alla rete.** Gli aggiornamenti arrivano in tempo reale via
  ``RealtimeObserver``; le scritture che non partono finiscono nella
  ``PendingWriteQueue``, persistita su disco, e si ritentano più tardi.

## Il flusso di una comanda

Un giro completo attraversa quasi tutti i pacchetti:

1. In sala si sceglie un ``MenuItem`` e lo si aggiunge alla bozza `OrderDraft`
   (nel pacchetto `EMOrderTaking`) — con i totali in `Money` e i controlli di
   overflow.
2. All'invio, `OrderSubmissionService` chiama
   ``OrderRepository/submitOrder(submissionId:tableId:covers:waiterId:lines:)``:
   il server salva le righe e le restituisce autorevoli (``OrderLine``).
3. Dalle righe si costruiscono i `PrintJob` per reparto e si stampano via
   `HardwareRegistry`, che indirizza ogni comanda alla sua `ReceiptPrinter` — in
   produzione una `EpsonReceiptPrinter`.
4. Se una stampa fallisce, la comanda è comunque a database: l'esito riporta i
   reparti rimasti senza carta, pronti per la ristampa.
