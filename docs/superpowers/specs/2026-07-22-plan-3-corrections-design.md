# Piano 3 — Correzioni di integrità e verificabilità

**Stato:** approvato il 22 luglio 2026.

## Obiettivo

Correggere il Piano 3 senza cambiarne i confini tra feature: il cameriere apre
un tavolo, compone una comanda con varianti, note e portate, salva la comanda
nel database e poi la stampa per reparto. `FloorPlanManager` e `OrderTaking`
restano indipendenti; `EMCore` contiene i dati e l'app compone le dipendenze.

## Decisioni

### Il database è l'autorità economica

Il client invia `menu_item_id`, quantità, varianti selezionate, nota e portata.
Non decide i campi economici congelati. Un trigger `BEFORE INSERT` legge il
menù, verifica che ogni variante richiesta esista con lo stesso delta, quindi
scrive `item_name`, `unit_price_cents` e `department` sulla riga ordine.

Le varianti salvate sulla riga sono oggetti `{name, price_delta_cents}`, non
semplici stringhe. Il prezzo unitario congelato è il prezzo base più la somma
dei delta selezionati. Modifiche successive al menù non cambiano righe già
inviate. Il ruolo `authenticated` può aggiornare soltanto la colonna `status`
di `order_lines`; prezzi, quantità, reparto e descrizione non sono mutabili.

### Una sola comanda aperta anche sotto concorrenza

`open_order` usa un singolo `INSERT ... ON CONFLICT` contro l'indice parziale
del tavolo aperto. Il vincitore restituisce il nuovo UUID; il concorrente legge
e restituisce lo stesso UUID. Una prova concorrente, non soltanto sequenziale,
verifica il contratto.

### Contratti Swift pubblici e coerenti

`Room`, `TableStatus` e i modelli menù necessari ai package feature espongono
initializer pubblici. `TableStatus` è `Hashable` per la navigazione SwiftUI.
Il modello `Order` promesso dal piano viene definito. `NewOrderLine` contiene
solo i campi che il client è autorizzato a proporre; i campi congelati restano
su `OrderLine` e sulla bozza locale usata per riepilogo e stampa.

### Varianti, note e portate sono realmente ordinabili

Toccando un piatto si apre una configurazione che permette quantità, varianti
strutturate, nota e portata. `OrderDraft` include i delta variante nel totale e
fonde due righe solo quando piatto, varianti, nota e portata coincidono. La
stampa separa i reparti e rende esplicite le intestazioni di portata.

### Salvataggio prima della stampa, provato automaticamente

La sequenza di invio vive in un servizio di `OrderTaking` con dipendenze
iniettate per persistenza e stampa. I test provano l'ordine delle operazioni:

- se il database fallisce, la stampa non parte e la bozza resta intatta;
- dopo il salvataggio, la bozza viene svuotata prima delle stampe;
- se una stampante fallisce, l'ordine resta salvato e l'esito elenca i reparti
  non stampati;
- ogni reparto riceve soltanto le proprie righe.

L'app costruisce gli adapter concreti con `OrderRepository` e
`HardwareRegistry`; non duplica questa logica nel modello SwiftUI.

## Sicurezza

Tutte le nuove tabelle hanno RLS. Sale e tavoli sono scrivibili soltanto da
postazioni admin. Sala, cassa e admin aprono ordini e inseriscono righe;
cucina può cambiare esclusivamente lo stato riga. La vista `table_status` usa
`security_invoker` e le funzioni revocano l'esecuzione a `PUBLIC` e `anon`.
I controlli DB verificano privilegi per colonna, prezzo congelato e RLS.

## Verifica

Ogni comportamento nuovo segue RED → GREEN. I gate finali sono:

1. test unitari di tutti i package;
2. test di integrazione EMCore contro Supabase locale;
3. `scripts/check_db.sh`, inclusi concorrenza e integrità economica;
4. build iOS con XcodeGen;
5. flusso sul simulatore: apertura tavolo, variante con delta, invio salvato,
   errore stampante visibile e tavolo occupato.

## Non obiettivi di questa correzione

Il Piano 3 corrente non implementa ancora editor geometrico, unione/split dei
tavoli, badge `pronta` o KDS: sono requisiti più ampi della roadmap che non
vengono introdotti di nascosto in una correzione di integrità del piano già
approvato. Le correzioni qui sopra chiudono invece tutti i difetti che
contraddicevano direttamente il goal e i vincoli del Piano 3.
