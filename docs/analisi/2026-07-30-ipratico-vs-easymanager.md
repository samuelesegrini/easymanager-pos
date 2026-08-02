# iPratico Eat vs easymanager — analisi strutturale

Data: 2026-07-30 · Fonti: screenshot reali App Store (Cook, Waiter, Hub, Menu, Kiosk, POS PRO),
sito ipratico.com, descrizioni App Store, e lettura del repo `/Users/zens/easymanager`.

## 0. Stato di questa analisi

Un primo tentativo con 9 agenti paralleli (`wf_e7bd93c9-50b`) è morto sul limite di sessione:
zero output strutturato. Il materiale qui sotto viene da tre fonti, tenute distinte perché
hanno affidabilità diversa:

- **Recuperato dai transcript** degli agenti morti (ragionamento completo su 4 dimensioni:
  dominio, design system, architettura, flussi/hardware).
- **Verificato di persona** — ogni `file:riga` citato qui è stato riletto. I due bug bloccanti
  del §2 li ho confermati aprendo i file.
- **Analisi diretta** degli screenshot e del codice per le dimensioni che gli agenti non hanno
  completato (mappa, presa comanda, KDS, cassa).

---

## 1. Cosa si vede davvero negli screenshot di iPratico

Non marketing: dettagli di interfaccia che implicano scelte di modello dati.

### 1.1 Mappa sala (`ipratico_mappa_tavoli.jpg`, `waiter-ipad-2.jpg`)

- È una **pianta vera**: muri disegnati con spessore, varchi per le porte, frecce di
  ingresso/uscita, sfondo color sabbia che delimita la stanza. Non una griglia.
- Le **sedie sono disegnate una per una** intorno al tavolo. I coperti si contano a occhio
  senza leggere un numero. Forma del tavolo reale: quadrato, rettangolo a 6, tondo.
- Lo stato è **colore delle sedie + disco bianco centrale con icona**: spunta verde = libero,
  posata rossa = occupato, mezzaluna gialla = terzo stato. Mai solo colore.
- In alto: selettore `Sale ▾` + segmented **`Monitor | Mappa`** — due viste sullo stesso dato.
- Tab bar: `Cassa · Tavoli · Clienti · Prenotazioni · Notifiche`.

### 1.2 Monitor tavoli (`waiter-ipad-1.jpg`) — la vista che a easymanager manca del tutto

Lista raggruppata per sala, con chip di filtro per sala in cima. Ogni riga:

`[icona stato] Tavolo A02   •  [6]   € 20.00`

- L'icona di stato è la stessa della mappa (coerenza).
- Alcune righe hanno un **disco con dentro un numero: `15'`, `30'`** — è il **tempo nello stato**.
- Il pallino blu = novità non vista. Il badge grigio = numero di righe/coperti.
- A destra: **totale corrente del tavolo**, oppure "4 ospiti" se non ha ancora ordinato.

Questa vista risponde a "come sta andando il servizio" in due secondi. La mappa risponde a
"dove siedo questa famiglia". Servono entrambe.

### 1.3 Cook KDS — tre viste, non due (`cook-ipad-1/2/3.jpg`)

| Vista | Cosa mostra |
|---|---|
| **Full Service** | Colonne-ticket. Barra colorata a sinistra **per canale** (giallo=tavolo, arancio=delivery, blu=takeaway). Header: icona canale + ora + `Table A01` + sottotitolo (`Veranda` = sala, o `#120AC`, o `#Luca Sartori`). Dentro: **separatori `Course 1` / `Course 2`** e il nome del cameriere. Footer: data, ora, timer verde. |
| **Multi View** | Card per categoria di produzione (`Frittura`, `Pesce`, `Pasticceria`). Le **varianti sono sotto-righe in corsivo** (`Dimensioni Medie`, `Dimensioni Grandi`) con quantità propria. |
| **Vista Rapida** | Due sole colonne `New | Ready` con maniglia `‹ ›` al centro per spostare. |

Barra superiore comune: avatar operatore, campanella con badge, due contatori (`8`, `20`),
**segmented `All | New | Preparation | Ready | Block`**, calendario (ordini programmati),
ricerca. Ogni riga ha un `>` per avanzare; ogni card un `⋮`.

Il concetto di **`Block`** è interessante: uno stato per la riga che non deve partire ora.

### 1.4 Cassa (`cook-ipad-4.jpg`)

Pannello destro con segmented **`Preconto | Scontrino | Fattura | Sc. parlante`**: il tipo di
documento si sceglie *prima* di chiudere. Poi `Seleziona cliente`, righe con modificatori
indentati (`- Senza formaggio`), raggruppamento per portata con **subtotale di portata**
(`First Course € 32.50`), CTA arancione `Paga`.

### 1.5 Pagamento (`ipratico_waiter_pagamenti-1.jpg`)

`Tavolo A02 / Totale da pagare / 29,00 € / Tap to Pay su iPhone`. Il POS bancario non è un
terminale separato: è l'iPhone del cameriere.

### 1.6 Cloud dashboard (`ipratico_cloud_dashboard.webp`)

Venduto con delta ↑↓, report operatori, report clienti, totalizzazioni, statistiche prodotto,
contabilità (Fatture/Sospesi/Ticket), ordini Tavoli vs Takeaway, chiusure giornaliere.
Otto numeri guardati la sera, non una BI.

---

## 2. Due bug che bloccano il go-live — verificati

Prima di qualsiasi miglioramento strutturale. Non sono opinioni di design.

### 2.1 La stampa LAN non può funzionare su dispositivo reale

`project.yml:73-80` — l'Info.plist dichiara solo `UILaunchScreen`,
`NSCameraUsageDescription`, `CFBundleURLTypes`. Mancano:

- `NSAppTransportSecurity` → `NSAllowsLocalNetworking: true`. Senza, ATS blocca `http://` verso
  un IP: la POST a `service.cgi` della TM fallisce con `-1022`.
- `NSLocalNetworkUsageDescription` → da iOS 14 senza questa chiave il permesso rete locale non
  viene mai chiesto e la connessione muore.
- `NSBonjourServices` → la discovery Bonjour della spec §7 non è nemmeno implementata
  (`HardwareAdminView` mostra solo host digitati a mano).

In simulatore non si vede: il simulatore condivide lo stack di rete del Mac. Sul primo iPad in
sala, ogni comanda stampata fallisce e l'errore viene riportato come problema di connettività.

**Fix**: tre chiavi in `project.yml`. Mezz'ora. Poi provare su ferro vero.

### 2.2 La build TestFlight punta a `127.0.0.1`

`Packages/EMCore/Sources/EMCore/SupabaseConfig.swift:15-16`:

```swift
let url = URL(string: env["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321")!
```

`ProcessInfo.environment` prende le variabili dallo **scheme di Xcode**. In una build
distribuita (TestFlight/Ad Hoc) quelle variabili non esistono: l'app cade sul default e cerca
Supabase su sé stessa. Non parte.

**Fix**: `Info.plist` con valori iniettati a build time (xcconfig), oppure `.xcconfig` +
`Bundle.main.object(forInfoDictionaryKey:)`. Tenere l'override da env solo per i test.

---

## 3. Analisi per dimensione

### A. Sala e mappa — il divario più grande

**Problema.** `FloorPlanView.swift:41-50` è una `LazyVGrid(.adaptive(minimum: 140))`. La spec §8
dice «la mappa è la schermata di lavoro principale (pattern iPratico)», ma quello che c'è è un
elenco di piastrelle ordinate dal database.

Il dato per farla bene **c'è già**: `supabase/migrations/00003_orders.sql:12-14` ha
`pos_x`, `pos_y`, `shape`; `OrderModels.swift:34-39` li espone in `TableStatus`. Nessuna view li
legge. Si trasporta la geometria dal DB alla UI e la si butta.

**Manca anche l'editor**: `RoleShellView.swift:83` — le sezioni admin sono
`[.hardware, .menu, .personale, .magazzino, .agenda, .clienti, .integrazioni, .cerca]`.
Nessuna sezione sale/tavoli. Oggi i tavoli si creano solo via SQL.

**Proposta A1 — mappa spaziale + editor (effort alto, impatto critico)**

Migrazione:

```sql
alter table rooms
  add column width_cm  int not null default 800,
  add column height_cm int not null default 600;

alter table tables
  add column rotation_deg int not null default 0 check (rotation_deg between 0 and 359),
  add column width_cm  int not null default 80,
  add column height_cm int not null default 80;

-- arredo non prenotabile: muri, bancone, colonne, piante
create table room_fixtures (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  kind text not null check (kind in ('muro','bancone','colonna','porta','pianta')),
  pos_x double precision not null, pos_y double precision not null,
  width_cm int not null, height_cm int not null,
  rotation_deg int not null default 0
);
```

Swift: `FloorPlanCanvas` che mappa cm→punti con una sola `GeometryReader` e uno `scaleFactor`,
tavoli in `.position(x:y:)`, sedie generate da `seats` + `shape` (funzione pura, testabile:
`chairAnchors(seats:shape:size:) -> [CGPoint]`). Editor in una sezione admin nuova con
`DragGesture` + snap a 10 cm + undo tramite stack di snapshot in memoria.

*Versione minima ponytail*: solo `.position()` sui `pos_x/pos_y` che già esistono, forme reali,
niente `room_fixtures`, niente editor — le posizioni si seedano in SQL una volta.
Sono ~60 righe e chiudono l'80% del divario percettivo.

**Proposta A2 — vista Monitor accanto alla Mappa (effort basso, impatto alto)**

Segmented `Monitor | Mappa` come iPratico. Il Monitor è una `List` raggruppata per sala:
icona di stato, nome tavolo, **tempo nello stato**, coperti, **totale corrente**.
Il totale corrente richiede una vista SQL:

```sql
create view table_running_total as
select o.table_id, sum(l.quantity * l.unit_price_cents) as total_cents
from orders o join order_lines l on l.order_id = o.id
where o.status = 'aperto' and l.status <> 'annullata'
group by o.table_id;
```

Su iPhone il Monitor dovrebbe essere il **default** (la mappa a 375pt è illeggibile), su iPad
la Mappa.

**Proposta A3 — stati del tavolo veri (effort medio, impatto alto)**

Oggi ci sono tre stati derivati (`occupied`, `reservedAt != nil`, libero) e la precedenza è
cablata in `FloorPlanView.swift:72-76`. Servono almeno: `libero · prenotato · occupato ·
ordinato · conto chiesto · da pulire`. "Conto chiesto" e "da pulire" sono quelli che fanno
girare i tavoli e oggi non esistono da nessuna parte.

**Proposta A4 — unione/divisione tavoli e spostamento clienti**

Promessi dalla spec §8, assenti dal codice (nessuna occorrenza di merge/unione).
Modello: `orders.table_id` diventa `orders_tables` (N:N) oppure, più ponytail,
`tables.merged_into uuid references tables(id)` — un tavolo unito punta al capofila e la mappa
lo disegna come blocco unico. Lo spostamento è un `update orders set table_id = ...`, che è
già permesso dalle policy: serve solo il gesto in UI.

**Cosa NON serve** a un singolo ristorante interno: rendering 3D, multi-piano con ascensori,
import planimetrie DWG, heatmap di redditività per tavolo.

---

### B. Presa comanda

**B1 — varianti strutturate.** `OrderTakingView.swift:345-347`: le varianti sono `Toggle` su una
lista piatta. Non esiste "scegli 1 di N", non esiste obbligatorietà. Una pizza senza scelta di
impasto passa; due cotture contemporanee passano.

```sql
create table variant_groups (
  id uuid primary key default gen_random_uuid(),
  menu_item_id uuid not null references menu_items(id) on delete cascade,
  name text not null,
  min_choices int not null default 0,
  max_choices int not null default 1,
  sort int not null default 0
);
create table variant_options (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references variant_groups(id) on delete cascade,
  name text not null,
  price_delta_cents int not null default 0,
  sort int not null default 0
);
```

UI: `Picker` per `max_choices = 1`, `Toggle` multipli altrimenti, bottone "Aggiungi"
disabilitato finché i gruppi obbligatori non sono soddisfatti.

**B2 — l'ordine già inviato è invisibile.** `OrderTakingView` mostra solo `draft` (stato locale).
Chi apre un tavolo già servito vede una comanda vuota e non sa cosa è stato ordinato. Serve una
sezione "Già inviato" che legge `order_lines` del tavolo, in sola lettura, con lo stato per riga.
È il singolo miglioramento più utile della schermata.

**B3 — invio granulare e richiamo portata.** Oggi c'è un solo `EMButton("Invia comanda")`
(riga 279). Servono: invio della sola portata selezionata, e il **richiamo** ("via i secondi")
che la spec §8 cita e che non esiste nel codice. Il richiamo è un evento verso il KDS:

```sql
alter table order_lines add column fired_at timestamptz;
-- "via i secondi del 12" = update fired_at = now() where order_id = ? and course = 2
```

Il KDS mostra le righe non ancora `fired` in una zona "in attesa" e le fa salire quando arrivano.

**B4 — storno di una riga inviata.** Non esiste. `order_lines.status` ammette solo
`inviata|in_preparazione|pronta|servita`: una riga sbagliata resta fatturata **e** scaricata dal
magazzino per sempre. Serve `annullata` + RPC `void_order_line(line_id, staff_id, reason)` che
scriva anche i movimenti di magazzino compensativi. Conto, pagamenti e report devono escluderla.

**Da non fare**: foto dei piatti nella griglia (costo di gestione alto, il cameriere conosce il
menù), dettatura vocale, listini multipli complessi. Per pranzo/cena bastano
`available_from`/`available_to` su `menu_items`.

---

### C. Kitchen Display

Il KDS è la parte meglio riuscita: la **barra di riepilogo sempre visibile**
(`KitchenViews.swift:13-28`) corregge davvero la lamentela n.1 documentata su Comanda Assistant.
Ma restano buchi operativi seri.

**C1 — manca l'undo (`bump back`).** `KitchenBoard.swift:85`: `guard let next = line.status.next`.
Lo stato avanza e basta. Toccare "pronta" per sbaglio è il bug operativo n.1 di ogni KDS al
mondo e qui è irreversibile dalla cucina. Serve `revert(_ line:)` con finestra di 60 secondi.

**C2 — le righe pronte non hanno colore.** `KitchenViews.swift:105` usa solo `strikethrough`, e
il pallino d'attesa (riga 115) continua a mostrare il livello *precedente*: un piatto pronto da
un minuto ha ancora il pallino rosso di quando era in ritardo. Lo stato riga e il livello
d'attesa sono due assi mescolati.

**C3 — niente filtri di stato né raggruppamento per portata.** iPratico ha
`All|New|Preparation|Ready|Block` e i separatori `Course 1/2` dentro il ticket. `KitchenTicket`
tiene le righe piatte. Il raggruppamento per portata è quasi gratis: `course` è già sulla riga.

**C4 — ricarica totale a ogni evento.** `KitchenBoard.swift:66-71`: ogni `TableChange` rifà
`activeKitchenLines(department:)`. Una comanda da 12 righe = 12 insert = 12 query complete, su
ognuno dei 4 iPad di cucina. Con 200 coperti è amplificazione N×M. Due fix, entrambi piccoli:
debounce di 250 ms sul pump, e filtro server-side sulla subscription
(`postgresChange(..., filter: "department=eq.\(department)")`), che oggi non c'è: ogni iPad
riceve gli eventi di tutti i reparti.

**C5 — canale solo per delivery.** `KitchenViews.swift:69-75`: solo `.delivery` ha il badge.
Sala e asporto sono indistinguibili. iPratico colora la barra laterale per canale.

**C6 — leggibilità a due metri.** Colonna fissa a 240 pt (riga 89), righe ~32 pt con padding 6
(riga 117), sfondo `.quaternary` (riga 90) che in cucina di sera sparisce. Il KDS si guarda da
lontano, con le mani sporche.

---

### D. Cassa

**D1 — lo split non esiste nella UI.** `Split.swift` implementa `splitEqually` con la
distribuzione corretta del resto (ottimo, e testato). `CheckoutView.swift:81-95` offre solo
`Contanti — tutto` ed `Elettronico — tutto`. Lo split **per consumazione** promesso dalla spec §8
— si spuntano le righe di chi paga — non c'è. È la funzione più richiesta a un conto italiano.

Modello: `payments` esiste già N:1 sull'ordine. Serve solo il legame riga→pagamento:

```sql
create table payment_lines (
  payment_id uuid not null references payments(id) on delete cascade,
  order_line_id uuid not null references order_lines(id),
  primary key (payment_id, order_line_id)
);
```

UI: modalità `Intero | Per consumazione | Alla romana | Per importo`; in "per consumazione" le
righe diventano selezionabili e il totale della selezione va al pagamento.

**D2 — nessun tipo di documento.** iPratico sceglie
`Preconto | Scontrino | Fattura | Sc. parlante` prima di chiudere. Qui c'è solo
`Batti scontrino e chiudi` (riga 97). Manca soprattutto il **preconto**, che è quello che il
cliente chiede per primo, e lo **scontrino parlante** (codice fiscale per la detrazione), che in
Italia serve davvero.

**D3 — niente sconti.** La spec §8 dice «sconti dietro permesso». Nessuna occorrenza di sconto
nel sorgente. Serve `orders.discount_cents` + `discount_reason` + `discount_by_staff_id`, e il
gate sul permesso (vedi F6).

**D4 — niente storno dopo lo scontrino, niente chiusura di cassa.** Nessun reso, nessun
riepilogo X/Z, nessun fondo cassa, nessuna quadratura contanti. `FiscalRegister.dailyClose()`
esiste nel protocollo (spec §7) ma non è richiamato da nessuna schermata: la chiusura fiscale
si fa dal registratore a mano.

**D5 — `Incasso` non è un pannello di chiusura.** Un numero solo. Vedi F2.

**D6 — Tap to Pay on iPhone** è la strada più realistica per il primo driver
`PaymentTerminal` vero: niente contratto con terminale fisico, richiede entitlement Apple +
un PSP che lo supporti (Nexi, SumUp, Adyen). Nel frattempo il "POS manuale" della spec regge.

---

### E. Design system — *(recuperato integralmente dall'agente)*

Oggi `EMDesignSystem` è **12 righe di tema** (`Theme.swift`: `cornerRadius`,
`tapTargetMinHeight`) + un bottone + il tastierino. È dichiarato come dipendenza da sei
pacchetti ma importato davvero solo in due. Non è un design system, è una cartella.

**E1 — vocabolario di stato unico (critico).** Lo stesso stato ha colori diversi in schermate
diverse, e lo stesso colore significa cose diverse nella stessa schermata:

- `.orange` = tavolo occupato, prenotazione in attesa, coda offline, nota sulla riga in cucina.
- `.blue` = tavolo **prenotato** (bordo) **e** piatti pronti al passe (capsula) — sulla stessa
  piastrella di `FloorPlanView`. Un tavolo occupato con roba al passe mostra arancione e blu
  insieme e non si capisce quale sia quale.
- Le righe pronte in cucina: nessun colore (vedi C2).

Soluzione: un solo `EMStatus` in EMDesignSystem con `tint`, `symbol`, `shape`, `label`
localizzata e **`priority`** (la regola di precedenza oggi cablata a mano in `FloorPlanView`
diventa una costante pubblica testabile), più `EMStatusBadge` che rende simbolo dentro forma con
accessibilità inclusa. Le conversioni (`EMStatus(table:)`, `EMStatus(line:)`) restano nei
pacchetti di dominio, così EMDesignSystem non dipende da EMCore.

Nota di dominio: `daServire` va trattato come **stato a sé con priorità più alta**, non come
badge sovrapposto — è esattamente la scelta di iPratico (icona dentro il disco del tavolo).

**E2 — token di colore e tipografia con varianti.** Nessun `colorScheme` in tutto il repo.
I riempimenti a `opacity(0.18–0.25)` diventano invisibili al buio in cucina e sotto il sole nel
dehors. Asset catalog con varianti light/dark/high-contrast (`emStatoLibero`, `emStatoOccupato`,
`emAttesaCalma/Media/Rossa`, `emSuStato`, `emSuperficieTessera`, `emSuperficieTicket`).

**E3 — tap target (effort bassissimo, impatto alto).** `EMTheme.tapTargetMinHeight = 56` è usato
**solo** da `EMButton`. Le righe del KDS — il controllo più toccato di tutto il locale — stanno a
~32 pt con padding 6. I `+`/`−` della quantità in comanda a ~22 pt. Il tastierino PIN è fisso
72×72 e non scala col Dynamic Type. Serve una scala (`compatto/riga/primario`) e un modifier
`.emTapTarget(.riga)`.

**E4 — nessun feedback sensoriale.** Zero `sensoryFeedback` nel repo. Le azioni irreversibili
(avanzare al passe, battere lo scontrino) avvengono in silenzio. Il suono del KDS è un
`AudioServicesPlaySystemSound` grezzo, senza annuncio accessibile e senza controllo utente.
Attenzione: **l'iPad non ha Taptic Engine** — in cucina l'aptica non arriva, servono suono e
pulsazione visiva; l'aptica serve sull'iPhone in sala.

**E5 — VoiceOver e Dynamic Type.** 5 modificatori di accessibilità in tutta l'app. Le
piastrelle si leggono come stringhe scollegate con lo stato codificato solo nel colore; i
pallini d'attesa il lettore li salta del tutto.

**E6 — `EMNotice` unico.** Sei presentazioni d'errore diverse sparse tra dieci view (testo
arancione inline, banner rosso, glass tinto). E il Liquid Glass va tenuto **in un posto solo**:
il tastierino. Il banner bianco-su-vetro-rosso di `SalaHomeView.swift:150` non garantisce
contrasto.

**E7 — `EMMoneyText`.** `Money.formatted()` restituisce `"12,50"` senza simbolo; `CheckoutView`
antepone `"€ "` a mano; `OrderTakingView` mostra gli importi nudi in quattro punti. VoiceOver
legge numeri senza unità.

---

### F. Dominio mancante — *(recuperato integralmente dall'agente)*

**F1 — non esiste un editor del menù.** `MenuListView` è in sola lettura. Non si può creare un
piatto, cambiare un prezzo, aggiungere una variante, marcare un esaurito. L'unico chiamante di
`setSoldOut` è un intent Siri. **Un ristorante non può funzionare senza cambiare i prezzi.**
Il database è già pronto: le policy admin in scrittura su `menu_items` ci sono.

In più: gli allergeni sono array di stringhe libere (`glutine`, `Glutine`, `glutine?` sono tre
allergeni diversi). Vanno chiusi sui 14 del Reg. UE 1169/2011 come enum.

E l'esaurito è un booleano eterno: senza un toggle admin resta esaurito per sempre. Soluzione
elegante e senza cron: `sold_out_at timestamptz` — è esaurito solo se marcato **oggi**, e domani
mattina il piatto torna disponibile da solo, come in un ristorante vero.

**F2 — il titolare non ha numeri.** Esiste solo `revenue_today`. Mancano scontrino medio,
venduto per fascia oraria, piatti più venduti, rotazione tavoli, performance camerieri.
E il tempo medio di preparazione **non è calcolabile**: `order_lines` ha solo `created_at` e uno
`status` testuale, il passe aggiorna lo stato senza registrare *quando*.

```sql
alter table order_lines
  add column started_at timestamptz,
  add column ready_at   timestamptz,
  add column served_at  timestamptz;

create function stamp_line_status() returns trigger as $$
begin
  if new.status = 'in_preparazione' and new.started_at is null then new.started_at := now(); end if;
  if new.status = 'pronta'          and new.ready_at   is null then new.ready_at   := now(); end if;
  if new.status = 'servita'         and new.served_at  is null then new.served_at  := now(); end if;
  return new;
end $$ language plpgsql;
```

Idempotente, zero modifiche al client: il KDS continua a funzionare com'è. Sopra ci vanno viste
(`daily_sales`, `hourly_sales`, `item_sales`, `staff_sales`, `table_turnover`) e un solo RPC
`report_day(date, tz)` che torna jsonb, `security definer`, ristretto a cassa/admin, che
restituisce **solo aggregati mai righe grezze**. Lato Swift: `ReportRepository` + `ReportView`
con Swift Charts (nessuna dipendenza nuova) che sostituisce `IncassoView`.

⚠️ Attenzione a una distinzione che oggi il codice ignora: `revenue_today` somma le **righe**
degli ordini chiusi = *venduto*. I punti fedeltà riscattati risultano come pagamento di metodo
`altro`. Venduto ≠ incassato, e il report deve mostrarli separati per metodo.

**F3 — magazzino: tre difetti che si sommano.**
- `apply_recipe_scarico` scarica solo per `menu_item_id`: "porzione doppia" e "senza guanciale"
  scaricano identico. Fix: `recipe_items.variant_name` con righe delta (quantità negative per le
  esclusioni), vincolo di unicità su `(menu_item_id, product_id, variant_name)`.
- Nessuno storno (vedi B4): un errore resta scaricato per sempre.
- La vista scadenze mostra i carichi **per sempre**: 10 kg caricati tre mesi fa risultano ancora
  10 kg in scadenza anche se consumati. Fix senza tracciabilità per lotto: residuo FIFO con
  window function, `least(qty_caricata, giacenza − somma_precedenti)` ordinando per scadenza.
- `record_movement` richiede admin: **la cucina, dove lo spreco accade, non può registrarlo.**
  Aprire il solo scarico al ruolo cucina, tenere carico e rettifica su admin.

⚠️ Rischio: il trigger di scarico gira dentro la transazione di `submit_order`. Un errore lì fa
fallire **la comanda**, non solo lo scarico. Va scritto in modo che non sollevi mai: una ricetta
incoerente produce zero righe, non un'eccezione.

**F4 — prenotazioni senza controllo di capienza.** Il vincolo anti-sovrapposizione è
**solo per tavolo**, e le prenotazioni dai portali nascono con `table_id` nullo: passano
sotto il radar. Si accettano 80 coperti alle 20:30 in una sala da 40 e nessuno protesta.
In più l'agenda costruisce le fasce dal min/max delle prenotazioni esistenti: **un giorno vuoto
non mostra nessuna fascia** — esattamente il contrario di ciò che serve a chi prende una
telefonata.

Fix: tabella `service_shifts` (giorno/data, ora inizio-fine, coperti max) + vista che somma i
coperti per slot da 30 minuti. Le prenotazioni esterne non si rifiutano mai (non puoi respingere
un portale a valle): si marcano "oltre capienza" e si mostrano in cima con l'avviso.

Nota: `customer_id` esiste nel DB ma l'editor non lo valorizza mai — il legame è codice morto,
e senza legame i `no_show` non si contano per persona.

⚠️ Cambiare la firma di `save_reservation` con un `p_force` **rompe i client vecchi a metà
deploy**: PostgREST risolve per nome e arità. Va creata la nuova accanto alla vecchia.

**F5 — food cost.** `products` non ha costo. Aggiungere `unit_cost_cents` sui **movimenti**
(non sull'anagrafica), vista `product_cost` con media ponderata sui carichi degli ultimi 90
giorni, vista `dish_cost` che unisce `recipe_items`. La UI deve dire "3 ingredienti su 7 senza
prezzo", mai una percentuale finta.

**F6 — l'identità dell'operatore non è verificata dal server.** `Staff.permissions` esiste nel
modello e non autorizza niente: tutte le policy guardano il ruolo della **postazione** (JWT),
non della persona. `submit_order()` e `record_payment()` accettano lo staff id come **input del
client**. Chiunque conosca un PIN su un iPad cassa può riscattare punti, incassare, scontare.
La spec §6 dice che il PIN «firma le azioni»: oggi la firma è un'autocertificazione.

Fix: `verify_pin` smette di tornare un booleano e crea una sessione:

```sql
create table staff_sessions (
  token uuid primary key default gen_random_uuid(),
  staff_id uuid not null references staff(id),
  expires_at timestamptz not null default now() + interval '12 hours'
);
create function has_permission(p_token uuid, p_perm text) returns boolean ...
```

Le RPC sensibili ricevono il token e derivano identità e permessi **lato server**.
12 ore, non 8: i turni spezzati.

⚠️ È il punto d'ingresso di ogni postazione: un bug qui chiude il locale. Va rilasciato
affiancando le nuove RPC alle vecchie con token opzionale per un ciclo, e con fallback
permissivo-e-loggato se `staff_sessions` non risponde.

**F7 — integrazioni: un piatto non mappato perde l'ordine.** Se `import_external_order` non
trova un PLU in `external_menu_map`, l'intero ordine fallisce e `IntegrazioniView` mostra
l'errore **senza modo di rimediare**: nessun editor di mappatura, nessun retry. È l'unico punto
dove i dati entrano senza intervento umano, ed è un cliente che ha pagato e non riceve niente.
Fix: colonna coi riferimenti mancanti sull'evento, sheet di mappatura, RPC
`retry_webhook_event` che rilegge il payload (l'import è già idempotente su `(source, external_ref)`).

E `DeliveryProvider.send()` è dichiarato e **mai chiamato**: quando la cucina segna pronto, il
portale non lo sa e il rider non parte.

---

### G. Architettura runtime — *(recuperato dall'agente, verificato)*

**G1 — "sala e cucina non possono convivere" è un bug, non un vincolo.**
`RealtimeObserver.swift:64`: `client.channel("public:\(table)")`. Il topic è la stessa stringa
per tutti, e `client.channel(topic)` restituisce **la stessa istanza**: due observer sulla stessa
tabella se la contendono e lo `stop()` di uno spegne l'altro. Il commento di `FloorPlanModel`
(righe 65-67) documenta questo come vincolo di dominio («una postazione è di sala **o** di
cucina») — ma è una limitazione autoinflitta. Il nome del topic è arbitrario: la binding
`postgres_changes` decide cosa arriva. Basta `client.channel("sala-\(UUID())")` e il vincolo
sparisce, aprendo l'iPad che fa cassa **e** sala.

**G2 — la coda offline protegge l'invio, non la composizione.** A freddo senza rete,
`SalaFlowModel.load()` fallisce, `categories` resta vuoto e `OrderTakingView` non mostra niente:
**non si può nemmeno scrivere** la comanda da mettere in coda. La coda diventa inutile proprio
quando serve. Non serve il local-first vero di iPratico: basta una cache JSON di menù e tavoli in
Application Support, riscritta a ogni load riuscito. Poche decine di righe.

**G3 — la coda non deduplica, non ritenta, non ha deadletter.** `flush()` viene chiamata **solo**
da `SalaHomeView.task`: se la rete torna mentre il cameriere è già in quella schermata, non
riparte niente. `flush()` cattura ogni errore e fa `break` senza distinguere connettività da
rifiuto permanente (usa `isConnectivity` all'`enqueue` e non al `flush`): un piatto esaurito
blocca la testa della coda per sempre. E il re-tap su "Invia" accoda lo stesso `submissionId`
due volte, mentre la UI promette che non crea doppioni.

**G4 — doppia ricarica per tap al passe.** `advance()` fa UPDATE + `load()`, e la stessa UPDATE
sveglia il pump Realtime che ricarica di nuovo. Senza contatore di generazione, la ricarica più
lenta può atterrare dopo quella più recente e mostrare dati vecchi.

**G5 — `closeOrder` scavalca il pagamento e usa l'orologio del client.** Una postazione di sala
può chiudere un ordine senza registrare pagamenti, e `closed_at` viene dal device: un iPad con
l'ora sbagliata falsa l'incasso del giorno. `closed_at` va messo dal server (`now()`), e la
chiusura va legata al saldo.

**G6 — avvio a freddo che espelle dal servizio.** `AppModel.start()` chiama
`StationRepository.myStation()`, che è una chiamata di rete: offline fallisce e la postazione
finisce nella schermata di **setup** a metà servizio, chiedendo credenziali che il cameriere non
ha. La `Station` va messa in cache locale.

**G7 — `metric_reports` senza retention.** Ogni device carica il payload MetricKit completo ogni
giorno, per sempre.

**Cosa va bene così com'è** (e non va toccato): l'idempotenza di `submit_order` su
`submissionId`; il ricaricare tutto invece di applicare i delta a mano nel KDS (il set di un
reparto è piccolo, sbagliare i delta costa di più); la scelta cloud-centrale contro
l'offline-first di iPratico, **a patto** di aggiungere G2; il non fallire in silenzio su stampa
e passe; la distribuzione della coda FIFO senza CRDT.

---

### H. Flussi, ruoli, hardware

**H1 — i ruoli sono troppo rigidi rispetto al lavoro vero.** `RoleShellView.swift:82-85`: la sala
ha `[.sala, .comande, .cerca]` — **nessuna sezione di incasso**: il cameriere non può incassare
al tavolo con l'iPhone, che è metà del senso di avere un iPhone in sala (e il caso d'uso che
iPratico copre con Waiter + Tap to Pay). La cassa non vede la sala: il titolare che passa
dall'una all'altra deve riconfigurare la postazione. Il ruolo dovrebbe determinare il **default**
e i permessi, non l'insieme chiuso delle schermate.

**H2 — il "pronto" arriva solo se guardi la schermata giusta.** Nessun `UNUserNotificationCenter`
nel repo, nessun background mode. Il badge sulla mappa richiede che l'app sia in primo piano su
quella vista. Con l'iPhone in tasca il cameriere non sa niente. Notifica locale a partire
dall'evento Realtime mentre l'app è attiva è quasi gratis; per l'app in background serve una push
vera (Edge Function + APNs) — costo reale, ma è il ritorno del flusso vitale 2.

**H3 — nessuna discovery Bonjour** (spec §7): gli IP delle stampanti si digitano a mano e non c'è
health-check periodico, solo stampa di prova manuale.

**H4 — cosa succede quando cade qualcosa.** RT giù: nessun percorso alternativo (né sospensione
né documento differito). Stampante di reparto giù: c'è la ristampa, buono. POS giù: c'è il
manuale, buono. La RT è l'anello scoperto.

---

## 4. Roadmap consolidata

Ordine per dipendenze reali, non per desiderabilità.

**Blocco 0 — sbloccare il go-live (1 giorno)**
§2.1 chiavi Info.plist · §2.2 configurazione Supabase per build distribuita.
Senza questo nulla del resto è verificabile su ferro vero.

**Blocco 1 — fondamenta trasversali (1-2 settimane)**
E1 `EMStatus` → E3 tap target → E2 token colore.
Va prima di mappa e KDS perché entrambi ci si appoggiano: farlo dopo significa riscrivere
due volte le stesse view. E3 da solo costa poche ore e si sente subito.
In parallelo, senza conflitti: G1 (topic univoco), G2 (cache di lettura), G5 (`closed_at` server).

**Blocco 2 — quello che impedisce di gestire il locale (2-3 settimane)**
F1 editor menù (senza, non si cambia un prezzo) → D3 sconti → F6 sessione staff (che D3 richiede
per il gate sul permesso) → B4/F3 storno riga + scarico compensativo.

**Blocco 3 — la sala come la vede iPratico (2-3 settimane)**
A2 Monitor (basso costo, alto ritorno, indipendente) → A1 mappa spaziale + editor → A3 stati
ricchi → A4 unione/spostamento.

**Blocco 4 — cassa completa (2 settimane)**
D1 split per consumazione → D2 tipi di documento (preconto per primo) → D4 chiusura di cassa.

**Blocco 5 — cucina (1-2 settimane)**
C1 undo → C2/C5 colore stato e canale → C3 filtri e portate → C4 debounce e filtro server-side.

**Blocco 6 — numeri e prenotazioni (2-3 settimane)**
F2 timestamp + viste + `report_day` → F4 turni e capienza → F5 food cost.

**Blocco 7 — se e quando servono**
H2 notifiche · F7 retry integrazioni · B1 varianti a gruppi · D6 Tap to Pay.

### Le 5 cose da fare per prime

1. **Info.plist (ATS + rete locale)** — oggi la stampa non funziona su nessun iPad vero.
2. **Config Supabase per build distribuita** — oggi la TestFlight non parte.
3. **Editor del menù** — un gestionale dove non puoi cambiare un prezzo non è usabile.
4. **Tap target a 44/56 pt sul KDS e sui `+/−`** — mezza giornata, si sente ogni servizio.
5. **`EMStatus` unico** — ogni schermata scritta prima va poi riscritta.

### Le 5 cose da NON fare

1. **Local-first vero con SwiftData/GRDB** — la cache JSON di G2 copre il 90% del beneficio a
   un ventesimo del costo. L'offline-first di iPratico serve a chi vende a mille locali.
2. **Foto dei piatti in comanda** — costo di gestione delle immagini alto, beneficio nullo per
   uno staff che conosce il menù. (Diverso se un giorno arriva il self-ordering.)
3. **Tabella di audit generale** — i campi "chi" su ordini, pagamenti e movimenti più la
   sessione staff rispondono già alla domanda, senza una tabella che cresce per sempre.
4. **Turni, presenze, cartellini, ferie** — è un altro prodotto, con dentro straordinari e
   diritto del lavoro. Un ristorante singolo li gestisce altrove.
5. **Tracciabilità per lotto, HACCP, inventario a conta cieca, ordini a fornitore** — la
   rettifica prodotto per prodotto che c'è già copre il caso reale finché le referenze sono
   centinaia e non migliaia.

---

## 5. Contraddizioni con la spec da risolvere prima di scrivere codice

| Spec | Realtà del codice |
|---|---|
| §8 «la mappa è la schermata di lavoro principale» | `FloorPlanView` è una `LazyVGrid`; `pos_x/pos_y/shape` letti dal DB e ignorati |
| §8 «Editor di sale/dehors» | Nessuna sezione admin per sale e tavoli: si creano via SQL |
| §8 «Unione/split tavoli» | Assente |
| §8 «split **per consumazione**» | `CheckoutView` offre solo "tutto contanti / tutto elettronico" |
| §8 «sconti dietro permesso» | Nessuno sconto in tutto il sorgente |
| §8 «Richiamo portata come evento verso il KDS» | Assente |
| §8 «varianti strutturate (niente note a voce)» | `Toggle` su lista piatta, senza obbligatorietà né "1 di N" |
| §6 «il PIN firma le azioni» | Lo staff id è input del client, mai verificato dal server |
| §7 «discovery Bonjour, health-check» | IP a mano, nessun health-check periodico |
| §3 «coda offline con retry» | `flush()` senza retry, senza backoff, senza deadletter, chiamata da un solo punto |
| §5 flusso 1 «stampa dal device mittente» | Corretto come progetto, ma ATS la blocca su dispositivo (§2.1) |
| §12 «una sola app invece di 3-4» | Mantenuta, e i ruoli chiusi (H1) la rendono più rigida di iPratico proprio dove la promessa era l'opposto |

Il punto trasversale: la spec descrive un prodotto che in diverse parti il codice non ha ancora.
Non è un difetto — è una v1 in corso — ma va deciso esplicitamente **cosa resta promessa e cosa
si taglia**, perché oggi la spec è usata come se fosse lo stato dell'arte.
