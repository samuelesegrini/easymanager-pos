# ``EMCore``

Il client live di EasyManager, senza tipi del database nell'interfaccia
pubblica.

## Overview

EMCore espone un solo punto di composizione, ``EMCoreClient``. L'host gli passa
una ``EMCoreConfiguration`` già risolta e riceve i moduli immutabili del
dominio, che vivono in `EMCoreDomain`.

Il vocabolario sta là, e il driver sta qui: chi consuma il dominio non deve
prendersi supabase-swift per farlo.

L'implementazione live usa Supabase internamente, ma chi integra il pacchetto
non importa il vendor, non conosce nomi di tabelle o RPC e non costruisce
repository. Le feature dipendono da interfacce piccole di loro proprietà; una
seconda persistenza può implementare quelle interfacce senza simulare un
database generico dentro EMCore.

Le operazioni asincrone pubbliche producono il fallimento tipizzato del
dominio. La cancellazione e l'incertezza di una mutazione restano esplicite. Le
osservazioni consegnano snapshot autorevoli e conservano l'ultimo valore utile
quando la connessione diventa temporaneamente stale.

Le letture idempotenti riprovano la connettività con un budget finito e jitter.
Una sessione scaduta viene aggiornata una sola volta e il successo è verificato
ripetendo la lettura originale. Le osservazioni uniscono le invalidazioni delle
risorse correlate, assorbono i burst e verificano ogni riconnessione con uno
snapshot fresco.

La riparazione automatica è limitata a letture idempotenti, riconnessione e
reload verificabili. Pagamenti, documenti fiscali, sconti, mance, prezzi,
riscatti loyalty, magazzino e operazioni distruttive richiedono conferma o
riconciliazione nella feature che ne possiede gli invarianti.

Per struttura, concorrenza e direzione delle dipendenze, vedi
<doc:Architettura>.

## Topics

### Composizione

- ``EMCoreClient``
- ``EMCoreClient/unavailable``
- ``EMCoreConfiguration``
- ``SessionPersistence``

### Approfondimenti

- <doc:Architettura>
