# Audit — easymanager visto dal titolare che amministra il proprio locale

**Data:** 6 agosto 2026 · **Ramo:** `refactor-pacchetti` (`6d512cd`)
**Metodo:** lettura dei 15 pacchetti, delle 24 migrazioni e dei 37 file di `App/`,
con la domanda «un ristoratore che ha comprato questo software riesce a mandare
avanti il locale da solo?». Ogni affermazione è verificata sul codice e citata.

Questo documento non ripete le tre analisi di luglio (`docs/analisi/`): dove un
buco era già noto lo dice e ne aggiorna lo **stato**, perché sapere che una cosa
manca da un mese è un'informazione diversa dal saperla mancante.

---

## 0. Verdetto in tre righe

Il **servizio** è costruito bene: sala, comande, cucina, cassa e fisco reggono un
turno vero, e il livello di cura di database e concorrenza è sopra la media del
settore. Quello che manca è **l'amministrazione**: il titolare non può
configurare il proprio locale senza aprire una console SQL, non sa quanto ha
incassato, e non può dimostrare chi ha fatto cosa. Sono tre buchi di natura
diversa e il terzo è quello che, in un controllo o in un ammanco, fa male davvero.

Una frase riassume tutto: **l'app sa far lavorare il locale, non sa farlo
amministrare.**

---

## 1. La mappa: cosa fa ogni pacchetto per chi amministra

| Pacchetto | Serve all'admin per | Superficie di scrittura |
|---|---|---|
| `EMCore` | tutto (repository, coda offline, realtime, PIN) | **10 repository, 4 in sola lettura** |
| `EMDesignSystem` | niente direttamente | — |
| `EMHardwareKit` / `EMEpsonEPOS` | stampanti e RT | nessuna: i dispositivi si leggono e basta |
| `EMFloorPlanManager` | disegnare la sala | **nessuna: la mappa si legge, non si costruisce** |
| `EMOrderTaking` | — (è di sala) | — |
| `EMKitchenDisplay` | — (è di cucina) | — |
| `EMCheckout` | conti, sospesi, fiscale | completa |
| `EMReservations` | agenda | completa, ma senza capienza |
| `EMLoyalty` | clienti, punti | clienti sì, **regole punti no** |
| `EMInventoryManager` | magazzino | carichi e prodotti sì, **ricette e costi no** |
| `EMIntegrationsKit` + 3 provider | delivery e portali | **nessuna: solo diario di sola lettura** |

Le sezioni che il ruolo `admin` vede sono nove
([RoleShellView.swift:85](../../App/Shell/RoleShellView.swift#L85)): Hardware,
Menù, Personale, Magazzino, Agenda, Clienti, Documenti, Integrazioni, Cerca.
**Quattro di queste nove sono schermate in sola lettura.**

---

## 2. §A — Quello che l'admin non può amministrare

Sono i buchi che costringono ad aprire Supabase Studio. Ognuno ha il database già
pronto: manca solo la strada per arrivarci.

### A1 — Il personale non si gestisce. *(bloccante)*

[`PersonaleView.swift:5`](../../App/Sections/PersonaleView.swift#L5) lo dichiara
da sé: «Sola lettura: qui si vede chi è in forza, non si modifica (quello è
amministrazione più avanti)». `StaffRepository` espone solo `activeStaff()`, e
fra le 31 funzioni del database **non esiste un `set_pin`**.

Conseguenza concreta: **assumere un cameriere richiede una query SQL.** Anche
licenziarlo — cioè togliergli il PIN con cui entra in cassa — richiede una query
SQL. La policy `admin_write_staff` esiste dalla 00001 e non la usa nessuno.

> Fix minimo: `PersonaleEditorView` + `set_pin(p_staff_id, p_pin)` security
> definer che fa `crypt()` server-side, come già fa `verify_pin`.

### A2 — La sala non si disegna. *(bloccante d'installazione)*

`TableRepository` ha due metodi, `rooms()` e `tableStatus()`: **entrambi di
lettura**. Non esiste un insert su `rooms` o `tables` in tutto il progetto
(le uniche scritture su `rooms` sono `setCoverCharge` e `setCounterRoom` in
`MenuRepository`). Eppure `tables` ha `pos_x`, `pos_y`, `shape`, `seats`
([00003_orders.sql:7](../../supabase/migrations/00003_orders.sql#L7)) — la mappa
è disegnabile, semplicemente nessuno può disegnarla.

La roadmap del Piano 3 prometteva «`FloorPlanManager` (**editor mappa**, stati
tavolo)»: è arrivata la seconda metà, non la prima.

Conseguenza: il locale nasce con i tavoli di `seed.sql` (86 righe) e **non può
aggiungere il dehors a maggio, spostare un tavolo, o cambiare i coperti di una
sala**.

### A3 — I dispositivi non si aggiungono.

`DeviceRepository` ha un metodo: `devices()`.
[`HardwareAdminView`](../../App/Sections/HardwareAdminView.swift) mostra, verifica
la raggiungibilità e stampa di prova — non aggiunge, non modifica, non dismette.
La colonna `stations.printer_map` (jsonb, dalla 00001) **non viene mai scritta da
nessuna parte**.

Conseguenza: una stampante nuova, un cambio di IP dopo un riavvio del router, una
RT sostituita in assistenza — tutto SQL.

### A4 — Una postazione nuova non si crea.

[`StationSetupView`](../../App/Setup/StationSetupView.swift) chiede email e
password di un utente Supabase che **deve già esistere**: il commento della 00001
dice «un utente Supabase per postazione, creato dall'admin», ma l'admin non ha
nessuna schermata per crearlo. Un iPad in più significa entrare nella dashboard
Supabase.

### A5 — Le ricette non si scrivono, quindi lo scarico automatico non esiste. *(feature costruita e irraggiungibile)*

`recipe_items` e il trigger `apply_recipe_scarico` esistono dal Piano 6. Ho cercato
`recipe_items` in tutto lo Swift del progetto: **compare solo in due commenti**,
mai in una query. Nessuna schermata, nessun metodo di repository scrive una
ricetta.

Conseguenza: lo scarico automatico del magazzino — la ragione per cui il Piano 6
esiste — **non si attiva mai in un'installazione reale**. Il magazzino funziona
solo se qualcuno registra a mano ogni scarico, cioè come un quaderno con lo
scanner.

Questo è il singolo divario con il rapporto costo/beneficio migliore di tutto
l'audit: il motore c'è, manca il volante.

### A6 — Il menù dei portali non si mappa, e un ordine perso resta perso.

Nessuna UI scrive `external_menu_map`. `import_external_order` fallisce l'ordine
**intero** se un PLU non è mappato, `IntegrazioniView` mostra l'errore in un
diario di sola lettura, e non esiste nessun `retry_webhook_event`.

Conseguenza: il giorno del go-live su Deliverect, ogni piatto va mappato in SQL; e
il primo piatto nuovo aggiunto dopo fa perdere ordini **già pagati dal cliente**
senza modo di recuperarli. Era il punto **F7** dell'analisi del 30 luglio:
**ancora aperto, verbatim**.

### A7 — Le regole punti sono dati, ma nessuno può cambiarli.

La 00010 è esplicita: «Le regole punti sono dati, non costanti sparse nel codice:
il titolare le cambia **senza una release**». `LoyaltyRepository.settings()` è di
sola lettura e non c'è nessuna schermata. La promessa del commento non è mantenuta:
per passare da 1 punto ogni euro a 1 ogni due serve comunque qualcuno con
l'accesso al database.

### A8 — Dettagli che si notano al secondo giorno d'uso

- `MenuRepository` ha `saveCategory` ma **non** `deleteCategory`: una categoria
  creata per sbaglio resta lì per sempre.
- Non esiste **nessun export**: cercando `ShareLink|csv|export|fileExporter|pdf`
  in tutto il codice, zero occorrenze. Il commercialista riceve gli scontrini
  fotografati.

---

## 3. §B — Il titolare non ha numeri (e quello che ha è etichettato male)

Era il punto **F2** del 30 luglio. **Stato: aperto, con un aggravante scoperto oggi.**

### B1 — ~~«Incasso di oggi» non è l'incasso di oggi~~ — **SBAGLIATO, corretto il 2026-08-08**

> Questa voce era un errore di lettura. Citavo la definizione di `revenue_today`
> in [00016:81](../../supabase/migrations/00016_coperto_nel_coperto.sql), ma la
> **00020 la ridefinisce**: dal 3 agosto somma i **pagamenti** del giorno meno i
> resi del giorno. È quindi davvero l'incasso, e il caso del sospeso che
> descrivevo — «entra nell'incasso senza che sia arrivato un euro» — non si
> verifica, perché un sospeso non ha pagamenti.
>
> Ho controllato la prima definizione e non l'ultima. Il testo originale resta
> qui sotto per non riscrivere la storia; quel che segue è falso dal 3 agosto.
> Restano veri B2 e B3, che sono la ragione per cui il Piano 15 esiste comunque.

### B1 (testo originale, superato)

[`IncassoView`](../../App/Sections/IncassoView.swift) mostra un numero solo, in
grande, e lo chiama *Incasso*. Quel numero viene da `revenue_today`, che somma le
**righe d'ordine** degli ordini chiusi
([00016:81](../../supabase/migrations/00016_coperto_nel_conto.sql#L81)) — cioè il
**venduto**, non il riscosso. Da quando esiste il conto sospeso (Piano 10) i due
numeri divergono per costruzione:

- un **sospeso** è un ordine `chiuso` senza pagamenti → entra nell'«incasso» di
  oggi anche se in cassa non è arrivato un euro;
- quando quel cliente salda tre settimane dopo, il pagamento si attacca a un
  ordine chiuso tre settimane fa → **quei soldi non compaiono nell'incasso di
  nessun giorno**;
- uno sconto punti è un pagamento di metodo `altro` che non tocca le righe → il
  venduto resta pieno.

Per un titolare che a fine serata conta il cassetto, questo numero **non
quadrerà mai**, e non c'è niente in app che spieghi perché.

### B2 — I buoni pasto sono stati aggiunti per contarli, e nessuno li conta.

La 00023 motiva il metodo di pagamento dedicato così: «è proprio **contarli** che
serve quando si manda la distinta all'emittente per farseli pagare». Ma non esiste
nessuna vista, RPC o schermata che aggreghi `payments` per `method`. Il dato è
registrato correttamente e **irraggiungibile**. Stessa cosa per la separazione
contanti/POS: senza di quella la cassa non si riconcilia.

### B3 — Tutto il resto dei numeri non esiste

Mancano, e nessuno è calcolabile oggi con una query: scontrino medio, coperti
serviti, venduto per fascia oraria, piatti più venduti, resa per cameriere,
rotazione tavoli, confronto con ieri / con lo stesso sabato dell'anno scorso,
percentuale di no-show, incidenza del coperto, valore del magazzino.

E i **tempi di preparazione non sono calcolabili in linea di principio**: ho
verificato che `order_lines` non ha ancora `started_at` / `ready_at` /
`served_at`. Il KDS cambia `status` senza registrare *quando*, quindi l'escalation
cromatica misura l'età della riga, non l'attesa reale. La patch proposta il 30
luglio (trigger idempotente, zero modifiche al client) **non è stata applicata**.

> Il costo di questa mancanza cresce ogni giorno: sono dati che, non registrati
> oggi, non si recuperano domani.

---

## 4. §C — Soldi, fisco e responsabilità

### C1 — Il PIN non autorizza niente. *(il buco più grave per un admin)*

Era **F6** il 30 luglio. **Stato: aperto.** Nessuna tabella `staff_sessions`,
nessuna funzione `has_permission` in tutto lo schema.

I fatti verificati oggi:

- Tutte le RLS guardano il ruolo della **postazione** letto dal JWT
  (`station_role()`), mai la persona.
- `submit_order`, `record_payment`, `record_movement`, `redeem_points` ricevono lo
  `staff_id` **come parametro dal client**: è un'autocertificazione.
- Di tutti i permessi in `staff.permissions`, **ne è applicato esattamente uno**:
  `prezzo_libero` (00014:385, 00015:193, 00018:116, 00024:336). Gli altri sono
  decorativi — i dati di preview usano `["cassa"]`, `["sala"]`, `["cucina"]`, che
  non sono permessi di niente.
- `PersonaleView` **mostra** quei permessi al titolare, il che li fa sembrare una
  configurazione di sicurezza. Non lo sono.

Per chi amministra significa due cose, entrambe serie: **non puoi delegare**
(chiunque abbia un PIN su un iPad cassa può incassare, scontare, riscattare punti,
fare un reso) e **non puoi ricostruire** (chi ha annullato quell'ordine da 180 €?).

### C2 — Non esiste un registro delle azioni sensibili.

Non c'è nessuna tabella di audit (l'unica `*_log` dello schema è
`menu_allergen_migration_log`, tecnica e una tantum). Lo `staff_id` è sparso su
`payments`, `stock_movements`, `fiscal_documents` — ma non c'è una sola vista che
risponda alla domanda che ogni titolare fa prima o poi: *cosa è successo di strano
ieri sera?* Annullamenti, storni, override di prezzo, resi, riscatti punti,
aperture di cassetto: nessuno di questi è sfogliabile.

Il caso peggiore è verificabile in una riga:
`cancel_order(p_order_id uuid)`
([00019:56](../../supabase/migrations/00019_banco.sql#L56)) **non ha nessun
parametro per la persona**. Un conto annullato non registra chi l'ha annullato,
da nessuna parte. La funzione si difende bene da un abuso ovvio (rifiuta un
ordine con incassi già registrati, righe 63-65), ma di un conto aperto e
cancellato prima di battere lo scontrino non resta traccia di autore.

Sommato a C1, il quadro è: **l'app non produce prove.**

### C3 — La chiusura Z non c'è. *(già a piano, ma va detto il costo)*

Noto e messo a Piano 12 (roadmap righe 46-54): `FiscalRegister.dailyClose()` e
`FiscalXML.zReport()` esistono dal Piano 2 e nessuna schermata li chiama.

L'effetto collaterale che vale la pena ripetere: il registro documenti e il
pulsante «Verifica invio» del Piano 10 controllano l'esito di **una trasmissione
all'AdE che l'app non sa provocare**. È l'unica funzione dell'app che dipende da
qualcuno che va a premere un tasto sulla stampante.

Manca anche il **rapporto X** (lettura di cambio turno) e — cosa che nessun piano
copre — la **prima nota di cassa**: fondo iniziale, prelievi, versamenti,
conteggio di chiusura con differenza attesa/contata. Senza quella, «incasso» resta
un numero di cui fidarsi sulla parola.

---

## 5. §D — Funzioni che esistono e vanno migliorate

### D1 — Asporto e delivery: il canale esiste, ma lo staff non può usarlo.

`OrderChannel` ha `sala`, `asporto`, `delivery`; `price_lists.channel` permette un
listino per canale; `resolve_price_list` sceglie quello giusto. Ma:

- `open_order` **non ha un parametro `channel`** e non lo valorizza mai: ogni
  ordine aperto da una postazione nasce `'sala'` (00014:181, 00018:150);
- l'unico posto dove `channel` diventa `asporto`/`delivery` è
  `import_external_order`, cioè il webhook dei portali;
- lato Swift, l'unica chiamata è `resolvePriceList(channel: .sala)`
  ([SalaFlowModel.swift:125](../../App/Sections/SalaFlowModel.swift#L125)).

Conseguenza: **il listino asporto è irraggiungibile per una telefonata presa al
banco.** Chi ordina d'asporto di persona paga i prezzi della sala, a meno che il
cassiere non cambi listino a mano ogni volta.

### D2 — Prenotazioni: nessuna capienza, e il legame col cliente è morto.

Era **F4**. **Stato: aperto** — nessuna `service_shifts`, nessun controllo di
coperti totali. Il vincolo anti-sovrapposizione è solo per tavolo, e le
prenotazioni dai portali nascono con `table_id` nullo: **passano sotto il radar**.
Si accettano 80 coperti alle 20:30 in una sala da 40 e nessuno protesta.

In più, verificato oggi:
[`ReservationEditor.swift:104`](../../Packages/EMReservations/Sources/EMReservations/ReservationEditor.swift#L104)
passa `customerId: existing?.customerId` — cioè **una prenotazione nuova non viene
mai legata a un cliente**. Il campo esiste nel database e nell'RPC, ma resta sempre
nullo. Quindi: i no-show non si contano per persona, un habitué che prenota non
viene riconosciuto, e la storia di un cliente si ferma agli scontrini.

Mancano anche caparra/acconto e qualsiasi promemoria al cliente.

### D3 — Magazzino: costo assente, scadenze che mentono, cucina esclusa.

Era **F3/F5**. **Stato: aperto su tutti e tre i punti.**

- **Nessun costo, da nessuna parte.** `products` ha `barcode, name, unit,
  min_stock` e niente altro; `stock_movements` non ha `unit_cost_cents`. Quindi:
  niente food cost, niente margine per piatto, **niente valore di magazzino**.
  Per un ristoratore è la metà mancante del conto economico: sa quanto vende, non
  sa quanto gli costa.
- **`expiring_lots` non sottrae mai i consumi**
  ([00008:105](../../supabase/migrations/00008_inventory.sql#L105)): mostra i
  `carico` con scadenza, con la quantità **caricata**. Dieci chili presi tre mesi
  fa e finiti da tempo risultano ancora dieci chili in scadenza. La schermata
  perde credibilità in due settimane, e una schermata di alert di cui non ci si
  fida è peggio che non averla.
- **`record_movement` richiede `admin`**
  ([00008:81](../../supabase/migrations/00008_inventory.sql#L81)): la cucina —
  dove lo spreco accade — non può registrarlo. O il titolare passa a segnare le
  rotture, o non si segnano.
- `apply_recipe_scarico` scarica per `menu_item_id` ignorando le varianti:
  «porzione doppia» scarica come una normale. (Accademico finché vale A5.)

### D4 — Documenti fiscali: si sfogliano, non si sommano.

`DocumentiView` fa bene il suo lavoro sul singolo documento. Ma non c'è un
totale per giorno, per tipo, per aliquota. Il registro dei corrispettivi — la cosa
che il commercialista chiede una volta al mese — va ricostruito a mano.

### D5 — Un dettaglio che diventerà un bug in produzione

`MenuRepository.priceOverrides` usa `Dictionary(uniqueKeysWithValues:)` su righe
lette dal database: due righe di `price_list_items` con lo stesso `menu_item_id`
— che **nessun vincolo impedisce** — fanno **terminare il processo**. Già trovato
nel design del refactor EMCore del 6 agosto; segnalato qui perché la cassa che
crasha durante il servizio è un problema del titolare, non solo del codice.
Il vincolo `unique (list_id, menu_item_id)` va aggiunto comunque, indipendentemente
dal fix Swift.

---

## 6. §E — Due rischi architetturali che paga il titolare

### E1 — Sala e cucina non possono convivere sullo stesso dispositivo.

`RealtimeObserver` usa `client.channel("public:\(table)")`
([riga 53](../../Packages/EMCore/Sources/EMCore/RealtimeObserver.swift#L53)): il
topic è la stessa stringa per tutti e il client restituisce **la stessa channel**,
quindi due observer sulla stessa tabella se la contendono. Il codice oggi lo
**documenta come vincolo** (righe 17-22, e il commento gemello in
`FloorPlanModel`), ma è un difetto di implementazione travestito da regola di
dominio.

Costo per il titolare: in un locale piccolo, dove lo stesso iPad fa sala e passe,
serve comprare un dispositivo in più. Il fix è un suffisso univoco nel topic.

### E2 — Lo schema è a locale singolo, e la strategia dice il contrario.

Le RLS della 00001 dichiarano «locale singolo» e non esiste nessuna colonna di
tenant. Ma la nota di progetto dice che l'applicativo **non è per un locale solo**
e che le regole di dominio vanno progettate come dato configurabile.

Non è un bug oggi: è una decisione da prendere **prima** che le tabelle diventino
trenta. Aggiungere `venue_id` a 27 tabelle con dati veri dentro costa dieci volte
tanto. Vale la pena decidere ora se la seconda sede sarà un'istanza separata (in
tal caso: chiuderla per iscritto e togliersi il pensiero) o una riga in più.

---

## 7. Priorità — l'ordine in cui li farei

Il criterio è: prima quello che **impedisce di vendere il prodotto**, poi quello
che **fa perdere soldi ogni giorno**, poi quello che **si accumula**.

| # | Intervento | Perché prima di altri | Sforzo |
|---|---|---|---|
| 1 | **Editor ricette** (A5) | Sblocca un intero piano già pagato: una schermata e il magazzino si scarica da solo | S |
| 2 | **Anagrafiche admin**: personale + PIN, dispositivi, sale e tavoli (A1-A4) | Senza queste il software non è installabile senza di te | M |
| 3 | **Report**: `started_at/ready_at/served_at` + viste + `report_day` + Swift Charts (B1-B3) | I dati non registrati oggi sono persi per sempre; e «Incasso» oggi dice il falso | M |
| 4 | **Identità e permessi server-side** (C1-C2) | È l'unica voce che riguarda la responsabilità legale del titolare | M/L |
| 5 | **Chiusura Z + rapporto X + prima nota** (C3) | Obbligo di legge; già a Piano 12 | M |
| 6 | **Costo prodotto e food cost** (D3) | La metà mancante del conto economico | M |
| 7 | **Capienza prenotazioni + legame cliente** (D2) | Un sabato sovrapprenotato costa più di un bug | S/M |
| 8 | **Mappatura menù esterno + retry** (A6) | Diventa urgente il giorno del contratto delivery, non prima | S |
| 9 | **Canale asporto in `open_order`** (D1) | Piccolo, ma sblocca i listini già costruiti | S |
| 10 | **Topic realtime univoco** (E1) | Un carattere di codice, un dispositivo risparmiato per locale | XS |

**Le tre da non fare adesso:** multi-sede (E2 — decisione, non codice),
fatturazione elettronica (il titolare l'ha esclusa il 2026-08-03), turni e costo
del lavoro (è un altro prodotto).

---

## 8. Nota di merito, perché un audit che elenca solo buchi mente

Le cose che questo progetto fa meglio di quasi tutti i gestionali che ho letto, e
che vanno protette dai refactor futuri:

- **Le regole di dominio sono dati**: coperto per sala, cardinalità dei menù
  composti, listini per canale, regole punti. È la scelta giusta e va estesa (il
  Piano 12 la applica al dialetto fiscale — è la direzione corretta).
- **I registri invece dei contatori**: punti e giacenze sono somme di movimenti,
  non colonne aggiornate. Non possono disallinearsi.
- **La sicurezza del database è seria**: `search_path` esplicito con `pg_temp` per
  ultimo, `pin_hash` revocato per colonna, la nota su `pgcrypto` e il DoS via
  `rpc/crypt`, il rovesciamento fail-open→fail-closed di `prevent_room_config_change`
  nella 00015. Roba che si vede raramente.
- **I commenti spiegano il *perché*, non il *cosa*.** Sono la ragione per cui
  questo audit si è potuto fare in un pomeriggio.
- **Il conto sospeso modellato senza uno stato nuovo** (00021) è la decisione di
  design migliore del progetto.

Il divario di questo prodotto non è tecnico. È che il lavoro fatto finora ha
servito **il turno**, e non ha ancora servito **chi il turno lo organizza**.
