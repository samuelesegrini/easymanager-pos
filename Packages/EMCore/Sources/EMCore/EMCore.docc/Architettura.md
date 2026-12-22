# Architettura

Come EMCore nasconde la persistenza, preserva l'incertezza e resta componibile.

## Overview

EMCore è un modulo profondo: offre operazioni del dominio e assorbe la
configurazione del client live, il formato wire, la traduzione degli errori e il
ciclo di vita realtime. Non offre query, nomi di tabelle o un client del vendor.

```text
Host app
   │ configura una volta, in un posto solo
   ▼
EMCoreClient ──► moduli di dominio immutabili e Sendable
   │
   ├── Orders / MenuCatalog / Tables / Kitchen
   ├── CheckoutLedger / Loyalty / Inventory
   └── Workforce / StationSession / Devices / OnlinePayments / Integrations / Reservations / Reports
   │              (facade pubblica, Domain/)
   │  ┄┄┄┄┄┄┄┄┄┄  interfaccia backend interna  ┄┄┄┄┄┄┄┄┄┄
   ▼
SupabaseOrders / SupabaseMenuCatalog / …   (Implementation/Supabase, internal)
```

Il taglio a metà del disegno è la ragione per cui i moduli si possono provare
senza un server: la facade pubblica parla con un'interfaccia interna, e in un
test quell'interfaccia è un adapter scritto a mano. Non è un punto di estensione
pubblico — chi vuole un altro database passa dalle interfacce delle feature.

## Configurazione esplicita

``EMCoreConfiguration`` contiene endpoint, chiave pubblica e strategia di
persistenza della sessione. Bundle, variabili d'ambiente, App Group, preview e
scelta fra sviluppo e produzione appartengono all'host. La costruzione di
``EMCoreClient`` valida i valori e fallisce con un ``EMCoreError`` tipizzato;
non termina il processo.

## Concorrenza

EMCore non impone `MainActor` globale. Client, moduli, valori ed errori sono
`Sendable`; gli actor interni proteggono soltanto lo stato mutabile del ciclo di
vita realtime. Letture indipendenti, come sale e stato tavoli, procedono in
concorrenza. I modelli SwiftUI restano isolati nella feature che li possiede.

Una sequenza di osservazione sottoscrive prima di caricare lo snapshot, così un
evento arrivato durante la lettura non si perde. Le raffiche vengono accorpate,
il buffer conserva il valore più nuovo, una disconnessione mantiene lo snapshot
precedente come `stale` e la cancellazione chiude il canale.

## Errori e cancellazione

Ogni operazione asincrona pubblica usa `throws(EMCoreError)`. Gli errori del
vendor vengono tradotti una sola volta e non attraversano il confine del
package. Per una mutazione, ``MutationDisposition`` distingue un tentativo non
inviato da un esito che potrebbe essere già stato committato.

La stessa distinzione vale per la cancellazione: interrompere una query non
cambia il dominio; interrompere una mutazione dopo il dispatch può richiedere
riconciliazione. Una feature non deve trasformare quell'incertezza in un retry
automatico.

## Feature-owned seams

EMCheckout, EMFloorPlanManager, EMKitchenDisplay, EMOrderTaking,
EMInventoryManager, EMLoyalty ed EMReservations possiedono le interfacce minime
di dati che consumano. I moduli EMCore sono gli adapter live; i test usano
adapter deterministici. È anche il punto di estensione per REST, SQLite,
CloudKit o un altro backend reale.

L'host costruisce il client una volta e consegna a ogni schermata il singolo
modulo — o l'interfaccia di feature — che usa davvero. Un modello o una vista
che tiene l'intero ``EMCoreClient`` è una dipendenza che nessuna preview e
nessun test riescono a sostituire.

EMCore non espone un protocollo database generico: query e CRUD allargherebbero
ogni feature ai dettagli della persistenza. Un secondo backend gestito da
EMCore verrà aggiunto solo insieme a una vera implementazione e a contract test
condivisi.

## Riparazione

``EMCoreRepair`` e ``AutoRepairPolicy`` descrivono azioni e budget condivisi;
gli invarianti restano nel modulo che li possiede. Sono automatiche soltanto le
azioni idempotenti e verificabili: rilettura, refresh della sessione,
riconnessione e ricostruzione di cache usa-e-getta.

Pagamenti, fiscalità, riscatti, prezzi, sconti, mance, inventario, cancellazioni
e mutazioni dall'esito incerto sono protetti. EMCheckout conserva la
riconciliazione fiscale e monetaria; EMOrderTaking persiste ogni intento prima
del dispatch e lo ripete con lo stesso identificativo idempotente. Un file
corrotto viene quarantinato e riportato, senza bloccare gli altri intenti.

## Stabilità 0.1

La baseline è Swift tools 6.3, Swift 6, iOS 27 e macOS 27. Fino a `1.0.0` sono
possibili modifiche source-breaking. La selezione della licenza è intenzionalmente
separata dalla qualità tecnica del pacchetto.
