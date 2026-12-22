# ``EMCoreDomain``

Il vocabolario di dominio di EasyManager, senza persistenza e senza dipendenze.

## Overview

È il pavimento su cui stanno i pacchetti di funzionalità. Contiene i valori del
dominio — ordini, menù, tavoli, cucina, cassa, loyalty, magazzino, personale,
postazione, dispositivi, integrazioni, prenotazioni — i moduli che li leggono e
li scrivono, il vocabolario dei fallimenti (``EMCoreError``) e l'osservazione
tipata (``ResourceUpdate``).

Non dipende da niente. È la ragione per cui esiste separato da ``EMCore``: sette
pacchetti lo consumavano attraverso il target completo e si portavano dietro
supabase-swift con i suoi sei pin transitivi, per codice che non chiamano mai —
nessuno di loro nomina `EMCoreClient`.

Chi deve **costruire** un client parla con ``EMCore``. Chi deve parlare il
dominio si ferma qui.

I moduli sono facciate: l'interfaccia è pubblica, l'adapter che la soddisfa no.
Il protocollo backend dietro ciascuna è `package`, quindi visibile a ``EMCore``
e ai doppi del pacchetto, e a nessun altro — è una seam di prova, non un punto
di estensione pubblico (vedi ADR-0001).

## Topics

### Moduli di dominio

- ``Orders``
- ``MenuCatalog``
- ``Tables``
- ``Kitchen``
- ``CheckoutLedger``
- ``Loyalty``
- ``Inventory``
- ``Workforce``
- ``StationSession``
- ``Devices``
- ``OnlinePayments``
- ``Integrations``
- ``Reservations``
- ``Reports``

### Errori e osservazione

- ``EMCoreError``
- ``MutationDisposition``
- ``ResourceUpdate``
- ``TableSnapshot``

### Postazione

- ``StationCredentials``

### Riparazione

- ``EMCoreRepair``
- ``AutoRepairPolicy``
- ``RepairSafety``
