# ``EMCore``

Il cuore del gestionale: i modelli di dominio, l'accesso a Supabase, il tempo reale e la coda offline.

## Overview

`EMCore` è il pacchetto su cui poggiano tutte le funzionalità. Contiene tre cose:

- **Il vocabolario del dominio** — ``Station``, ``Staff``, ``MenuItem``,
  ``Order``, ``TableStatus``… i tipi valore, `Codable` e `Sendable`, che tutta
  l'app condivide.
- **L'accesso ai dati** — un repository per area (``MenuRepository``,
  ``OrderRepository``, ``TableRepository``, ``StaffRepository``,
  ``DeviceRepository``), sottile strato sopra Supabase. Le scritture delicate
  passano da RPC lato server.
- **La resilienza** — ``RealtimeObserver`` per gli aggiornamenti in tempo reale
  e ``PendingWriteQueue`` per non perdere una comanda quando la rete cade.

Il denaro non vive qui: gli importi sono `Money`, nel pacchetto `EMHardwareKit`.
`EMCore` non sa nulla di stampanti o marche — di quello si occupa `EMHardwareKit`.

Per il quadro d'insieme di tutti i pacchetti, vedi <doc:Architettura>.

## Topics

### Essenziali

- <doc:Architettura>

### Postazioni e personale

- ``Station``
- ``StationRole``
- ``Staff``

### Menù

- ``MenuCategory``
- ``MenuItem``

### Sala e tavoli

- ``Room``
- ``TableStatus``

### Ordini

- ``Order``
- ``OrderChannel``
- ``OrderStatus``
- ``OrderLine``
- ``OrderLineStatus``
- ``OrderVariant``
- ``NewOrderLine``

### Repository

- ``MenuRepository``
- ``OrderRepository``
- ``TableRepository``
- ``StaffRepository``
- ``StationRepository``
- ``DeviceRepository``
- ``DeviceRow``

### Tempo reale e coda offline

- ``RealtimeObserver``
- ``TableChange``
- ``PendingWriteQueue``
- ``PendingWrite``
- ``WriteSender``

### Autenticazione e PIN

- ``PinService``
- ``PinPadModel``

### Configurazione

- ``SupabaseConfig``
- ``emJSONDecoder``
