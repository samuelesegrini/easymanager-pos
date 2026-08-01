# iPratico Eat vs easymanager — analisi profonda e proposte strutturali

Data: 2026-07-30 · Autore: sessione di analisi · Stato: proposta, nulla implementato

Aggiorna e approfondisce l'allegato §12 della spec
(`docs/superpowers/specs/2026-07-19-easymanager-design.md`), che era basato su fonti
testuali. Questa analisi è basata anche sulle **UI reali** di iPratico.

---

## 0. Metodo e fonti

| Fonte | Cosa ho guardato | Valore |
|---|---|---|
| `ipratico.com/ipratico-eat/` + 9 pagine prodotto | copy funzionale, FAQ, elenco moduli | medio (marketing) |
| **Screenshot App Store** di *Cook* (5), *Waiter* (4 iPad + 4 iPhone), *Hub* (5), *POS PRO* (4), *Menu Self Order* (6), *Kiosk* (4) | **UI reale, leggibile, con dati finti realistici** | alto |
| `ipratico_mappa_tavoli.jpg`, `ipratico_cook_sala_cucina.png`, `ipratico_cloud_dashboard.webp` | mappa sala in uso, composito cassa+KDS+waiter, dashboard | alto |
| Descrizioni App Store complete dei 7 prodotti | feature list dichiarata dal produttore, non dal marketing | alto |
| Codice easymanager: 3.879 righe di UI, 13 migrazioni, 8 piani | stato reale dell'implementazione | — |

Le 26 immagini scaricate e le descrizioni sono in
`/private/tmp/claude-501/.../scratchpad/{as,shots}` (sessione corrente, effimero).

> Nota di processo: il fan-out multi-agente lanciato per questa analisi è morto sul
> limite di sessione (9 agenti su 9, `session limit`). L'analisi qui sotto è fatta
> in linea, a mano, sulle fonti elencate.

---

## 1. Che cosa è davvero iPratico Eat

Non è un'app: è una **costellazione di 8 app iOS separate** che condividono un backend.

```
        Hub            →  disegna la mappa (CAD), la esporta su Eat
        Eat  (iPad)    →  cassa: griglia prodotti + conto + documenti fiscali
        Waiter (iPhone/iPad) → mappa/monitor tavoli + presa comanda + pagamento
        Cook (iPad)    →  KDS con 3 viste
        Menu / Kiosk   →  self-ordering cliente (tavolo / totem)
        EatUp          →  ordini online (home + in store con QR)
        Cloud          →  report e KPI
        Digital Tip / FitBiz → mance/recensioni, obiettivi staff
```

**Conseguenza architetturale che ci riguarda:** ogni app ha una sua identità visiva e
un suo modello di navigazione (Waiter = tab bar giallo/oro, Cook = liste blu su
bianco, Hub = editor scuro giallo, Eat = arancio). Non c'è un design system unico:
c'è un *ecosistema di prodotti separati venduti insieme*.

La scelta di easymanager — **una sola app che mostra la faccia del ruolo**
(`RoleShellView` + `RoleSection.forRole`) — è strutturalmente migliore per un singolo
ristorante: un solo binario da distribuire, un solo aggiornamento, nessuna
sincronizzazione tra app. **Non cambiarla.** Ma va sfruttata: oggi le facce sono
quattro liste di sezioni; potrebbero essere quattro *layout* con densità e priorità
diverse (§6.9).

---

## 2. Analisi UI: pattern estratti dagli screenshot

### 2.1 Mappa sala (Waiter / Eat) — lo screenshot più importante

Cosa si vede in `waiter-ipad-2` e `ipratico_mappa_tavoli`:

| Elemento | Come è fatto | Perché funziona |
|---|---|---|
| Perimetro sala | muri grigio scuro spessi, **interruzioni = porte**, freccia = direzione d'ingresso | il cameriere riconosce la sala fisica in un colpo d'occhio, non deve mappare mentalmente |
| Tavoli | forma reale (quadro / rettangolo 6 posti / rotondo), **sedie disegnate una per una** attorno | i coperti si *contano*, non si leggono; a distanza il tavolo da 6 si distingue da quello da 2 |
| Stato | **le sedie sono colorate**, il corpo del tavolo resta bianco; al centro un glifo in cerchio | doppia codifica (colore + forma) e contrasto massimo sull'etichetta |
| Codice colore | rosso = in servizio, bianco/grigio = libero, giallo = attenzione (conto/attesa) | tre stati, non dieci |
| Etichetta | nome tavolo sotto il glifo, non dentro | non litiga col glifo, resta leggibile su qualsiasi fondo |
| Nome sala | in overlay nell'angolo (`PIANO`, `Azzurra`) + selettore in alto | conferma dove sei quando cambi sala |
| Toggle | segmentato **`Monitor tavoli | Mappa tavoli`** | la stessa verità in due formati: mappa per orientarsi, lista per lavorare in massa |

### 2.2 Monitor tavoli (lista) — `waiter-ipad-1`

Il *gemello* della mappa, e nella pratica probabilmente lo schermo più usato:

- chip orizzontali delle sale (`Yellow light`, `Piano`, `Sala belvedere`, `Blue`, `Giardino`…) + lista **raggruppata per sala**
- per riga: **glifo di stato** · nome tavolo · **pallino blu** (c'è una notifica: piatto pronto) · **pill grigio col numero di coperti** · a destra **importo corrente** oppure "4 ospiti" se libero
- glifi di stato osservati: ✓ verde (libero), forchetta rossa (in servizio), — blu (chiuso/da pulire), mezzaluna gialla (attesa), **cerchio-timer con `15'` / `30'`** = *minuti di permanenza del tavolo*
- campo di ricerca con **microfono** (dettatura)

Il **timer di permanenza per tavolo** è il dettaglio più intelligente di tutta la UI
iPratico: dice al maître dove sta per liberarsi un tavolo, e dove qualcuno è
piantato da 90 minuti. Costo di implementazione per noi: zero dati nuovi
(`orders.opened_at` esiste già).

### 2.3 Presa comanda (Waiter) — `waiter-ipad-3`

```
┌ ‹ Lista        Tavolo A02          € 37,50   ⋯ ┐
│ Corsa 1                                        │
│  1  Uova alla benedict        € 12,00     ➤    │  ← invio riga singola
│  2  Spaghetti alla bolognese  € 15,00     ➤    │
│  1  Insalata di mare           € 8,50     ➤    │
│  Invia Corsa                                   │  ← invio per corsa
├────────────────────────────────────────────────┤
│            Prodotti / Listino ▾           🎤   │  ← selettore listino + voce
│  [foto][foto][foto][foto][foto][foto]          │  ← griglia a pagine (• • •)
│  [chip categorie scorrevoli ………………………]         │
│  Cerca        Agg Corsa      [INVIA ORDINE]    │
└────────────────────────────────────────────────┘
```

Tre granularità d'invio (riga → corsa → ordine), listino commutabile,
griglia **a pagine** invece che a scroll continuo (la memoria motoria del cameriere
funziona per posizione: "la birra è in fondo a destra di pagina 2"), foto sui piatti.

### 2.4 Cassa (Eat / POS PRO) — `cook-ipad-4`, `pospro-ipad-1`, `pospro-ipad-3`

- barra di contesto sempre visibile: **operatore · tavolo/sala · CLIENTE ✕ · LISTINO 1**
- tab documento: **`Preconto | Scontrino | Fattura | Sc. parlante`** — il tipo di documento fiscale è una *scelta esplicita prima di chiudere*
- righe con modificatori come sotto-righe rientrate (`- Formaggio Cheddar`, `- Salsa barbecue`) e **totale per corsa** (`First Course € 32,50`)
- split: `SEPARA CONTO` con travaso bidirezionale (`AGGIUNGI TUTTO »»»` / `««« ANNULLA`), `CONTO ALLA ROMANA` con stepper + `DIVIDI`, poi `ACCORPA` / `SEPARA` / `ANNULLA DIVISIONI`, `STAMPA TUTTO`
- le parti del conto sono **tab `U.1 | U.2 | …`**: ogni parte ha il suo documento e il suo metodo

Visivamente è la parte più datata di iPratico (gradienti grigi, densità da iOS 7).
La nostra `CheckoutView` a `List` è più pulita — ma le manca metà delle funzioni (§4).

### 2.5 KDS Cook — tre viste, `cook-ipad-1/2/3`

**Vista ticket (Full Service)**

```
 avatar 🚩² │ 8 │ [20]      All ‹New› Preparation Ready Block      📅 🔍 ⋯
┌───────────────┐┌───────────────┐┌───────────────┐
│▌🍽 13:30    ⋮ ││▌🛍 13:30    ⋮ ││▌🥤 13:30   ⋮ │  ▌ = accento canale
│ Table A01 [20]││ Delivery  [20]││ Takeaway [20]│  giallo/arancio/blu
│ Veranda       ││ #120AC        ││ #Luca Sartori│
│ Course 1      ││ Order  A.De L.││ Order A.De L.│  ← gruppo portata / cameriere
│ 1 Spaghetti 2➤││ 1 Spaghetti  ➤││ 1 Spaghetti ➤│
│ …             ││               ││              │
│ Course 2      ││               ││              │
│ 2 Tagliata   ➤││               ││              │
│ 7 March 13:00 05:00 (verde)                     │  ← timer per ticket
```

- barra d'insieme in alto: notifiche, contatori, **filtro di stato a segmenti**, coda ordini programmati (📅)
- accento colorato per **canale** (sala / delivery / takeaway), non solo un badge
- header ricco: canale, ora, tavolo, **sala**, numero ordine o **nome cliente**, conteggio pezzi
- corpo raggruppato per **portata**; riga = qty + nome + chevron per avanzare
- footer con orario e timer

**Multi View (aggregata per reparto/ruolo)** — `cook-ipad-2`: card per categoria di
produzione (`Frittura`, `Pesce`, `Pasticceria`) con `12 products` + pill di conteggio, e
**le varianti come sotto-riga in corsivo** (`Dimensioni Medie`, `Dimensioni Grandi`) con
la loro quantità. **Ogni riga ha il chevron: si completa dalla vista aggregata.**

**Vista Rapida (Quick Service)** — `cook-ipad-3`: due colonne `New | Ready` con
handle `‹ ›` al centro per spostare, accento blu/verde per colonna.

**Notifica push** — `cook-ipad-4`: banner `Tavolo 1 / Linguine ai frutti di mare` con
icona cuoco, **sia su iPad che su iPhone**: il piatto pronto arriva al cameriere anche
se non sta guardando la mappa.

### 2.6 Hub — l'editor di mappa che noi non abbiamo

`hub-ipad-1..4`, l'unica app iPratico con UI moderna e la più tecnicamente ambiziosa:

1. **Disegno del perimetro**: editor vettoriale a vertici su griglia scura, con
   **misure reali in metri sui lati** (`7.00`, `6.00`, `0.50`, `0.80`) editabili;
   toolbar verticale: aggiungi punto / aggiungi segmento / rimuovi punto / curva /
   **porta** / **finestra**; undo e cestino in basso.
2. **Aree e stanze**: si dipingono poligoni colorati dentro il piano
   (`STANZA ARANCIO`, `STANZA ROSSA`) → sono le "sale".
3. **Arredo**: catalogo con **dimensioni reali e coperti**
   (`Tavolo A5 · 80x120 cm · 6 ospiti`, `Banco bar · 80x160 cm · 6 ospiti`), icone
   per forma.
4. **Gestione piani**: più piani (`Piano terra`, `Giardino`) esportati su Eat.

Il punto non è il CAD: è che **la mappa è un modello metrico**, non un'immagine. Da lì
derivano gratis: coperti coerenti, sedie disegnate, unione tavoli sensata, stampa
della pianta, e — in prospettiva — assegnazione automatica dei tavoli in base ai
coperti della prenotazione.

### 2.7 Cloud — la dashboard

`ipratico_cloud_dashboard`: `Venduto` con delta ↑1974/↓287, calendario, `Report
operatori` (barre per cameriere), `Report clienti`, `Totalizzazioni` (donut 75%),
`Statistiche di prodotto` (due serie), `Contabilità` (Fatture/Sospesi/Ticket),
`Chiusure` (barre per giorno), `Ordini` (donut 30% Tavoli / 70% Takeaway).
Nota: nessuna metrica di **tempo di preparazione**. È un buco loro, e una nostra
occasione (§6.7).

---

## 3. Punteggio funzionale: dove siamo

Legenda: ✅ fatto · 🟡 parziale · ❌ assente · ⛔️ fuori scope dichiarato

| Area | iPratico | easymanager | |
|---|---|---|---|
| Mappa sala spaziale con arredo | Hub + Eat/Waiter, metrica | `LazyVGrid` di tile; `posX/posY` decodificati e **mai usati** | ❌ |
| Editor mappa | CAD completo | nessuno (promesso nel piano 3) | ❌ |
| Monitor tavoli (lista) | raggruppata per sala, importo, coperti, timer | `ComandeAperteView` (solo occupati) | 🟡 |
| Timer permanenza tavolo | `15'`/`30'` in lista | `openedAt` c'è, non mostrato in mappa | ❌ |
| Stati tavolo | 5-6 stati + notifica | `occupied` bool + `reservedAt` + `readyCount` | 🟡 |
| Unione/split tavoli | sì | nessuna traccia (promesso §8) | ❌ |
| Presa comanda | riga / corsa / ordine, listino, foto, pagine | solo invio ordine intero; sheet obbligatoria per ogni piatto | 🟡 |
| Coperti | assegnati/chiesti | **indovinati**: `covers: table.covers ?? table.seats` | ❌ |
| Richiamo portata ("via i secondi") | sì (implicito nelle corse) | nessuna traccia (promesso §8 + piano 4) | ❌ |
| KDS vista ticket | ✅ ricca | ✅ colonne, escalation, note | ✅ |
| KDS barra d'insieme | ✅ | ✅ (nostro punto di forza dichiarato) | ✅ |
| KDS vista aggregata | ✅ **con azione** | 🟡 **sola lettura**: il cuoco non può completare | 🟡 |
| KDS filtro stato | segmenti All/New/Prep/Ready/Block | assente | ❌ |
| KDS coda programmata | ✅ | assente (promesso piano 4) | ❌ |
| KDS undo | assente anche in iPratico | assente | ❌ |
| Esaurito dalla cucina | ✅ | solo via Siri (`MarkSoldOutIntent`); la cucina non ha la sezione menù | 🟡 |
| Notifica piatto pronto | **push APNs** | badge in mappa, solo con la vista aperta | 🟡 |
| Preconto | ✅ tab dedicata | `PrintJob` lo supporta, **nessuna UI lo stampa** | ❌ |
| Split per consumazione | ✅ travaso righe | `subtotal(of:in:)` **scritto e mai chiamato** | ❌ |
| Split per importo | ✅ | assente | ❌ |
| Alla romana | ✅ | ✅ `splitEqually` + `SplitControls` | ✅ |
| Sconti manuali con permesso | ✅ | solo riscatto punti loyalty | ❌ |
| Fattura / scontrino parlante | ✅ | assente | ❌ |
| Reso / annullo documento | ✅ | assente, `payments` senza `voided_at` | ❌ |
| **Chiusura fiscale giornaliera** | ✅ | `dailyClose()` implementato, **mai chiamato da nessuna UI** | ❌ |
| Importo cassa→POS senza ridigitare | ✅ | ✅ `PaymentTerminal.pay(amount)` | ✅ |
| Loyalty | tessere, punti | ✅ tessera, punti, riscatto | ✅ |
| Prenotazioni | agenda + portali | ✅ agenda + TheFork/Google | ✅ |
| Accomoda dalla mappa | tap sul tavolo | solo swipe in agenda; la mappa mostra ma non agisce | 🟡 |
| Magazzino scan-first + lista spesa | sì | ✅ | ✅ |
| Scarico per ricetta | sì | ✅ trigger Postgres | ✅ |
| Delivery via hub | Deliverect | ✅ `EMDeliverect` + edge function | ✅ |
| Report / KPI | Cloud completo | `IncassoView`: **un solo numero** | ❌ |
| Self-order / Kiosk / QR pay | 4 prodotti | fuori scope (spec §12) | ⛔️ |
| Multi-sede, AI, licensing | sì | fuori scope | ⛔️ |

**Sintesi onesta:** i tre flussi di andata (comanda → cucina → pronto) e le
integrazioni sono a posto. Il **ritorno** (conto, documenti, chiusura) e la
**rappresentazione della sala** sono i due buchi grossi. Cinque promesse della spec
sono ancora carta: editor mappa, unione tavoli, richiamo portata, split per
consumazione/importo, coda programmata.

---

## 4. Debito già presente: codice che promette e non mantiene

Da correggere perché è *peggio* di una funzione assente — sembra fatta.

| Dove | Cosa |
|---|---|
| `Bill.swift:33` | `subtotal(of:in:)` pubblica, testabile, **zero chiamanti**: lo split per consumazione della spec §5 non esiste |
| `OrderModels.swift:35-37` | `posX`/`posY` decodificati da Postgres e ignorati dalla vista: la mappa non è una mappa |
| `EpsonFiscalRegister.swift:45` | `dailyClose()` funziona e non è raggiungibile: **la chiusura giornaliera è un obbligo di legge** |
| `SalaFlowModel.swift:144` | `covers: table.covers ?? table.seats` — i coperti sono *inventati*, e da lì passano statistiche e coperto in conto |
| `KitchenAggregateBoard` | vista di sola lettura: il friggitore vede "8 fritture" e non può marcarle |
| `RoleSection.forRole(.cucina)` | `[.cucina]`: la cucina non può segnare esaurito (spec §5 flusso 2 dice il contrario) |
| `KitchenBoardView` | `AudioServicesPlaySystemSound(1007)` — suono di sistema, **muto se l'iPad è in silenzioso**, non configurabile, uguale per ogni evento |
| `EMTheme` | due costanti (`cornerRadius`, `tapTargetMinHeight`); i colori di stato sono letterali sparsi in 5 pacchetti |

---

## 5. Problemi strutturali non funzionali (visti nel codice)

### 5.1 Realtime: refetch completo a ogni cambio riga

`KitchenBoard.start()` e `FloorPlanModel.startLiveUpdates()` fanno la stessa cosa: a
**ogni** evento su `order_lines` rifanno la query intera.

Al picco: 6 camerieri × 1 invio da 8 righe = 48 eventi in 30 s × N device in
ascolto = ~50 query complete per device al minuto. Con 200 righe attive su un iPad
del 2020 si vede.

**Struttura giusta:** patchare lo stato dal payload della riga (Supabase Realtime lo
manda), e riscaricare solo come riconciliazione con debounce (es. ogni 30 s o dopo un
errore). Il refetch diventa la rete di sicurezza, non il meccanismo.

### 5.2 Un solo osservatore Realtime per processo, per convenzione

Il commento in `FloorPlanModel` dice che sala e cucina non possono coesistere perché
si contenderebbero la channel `order_lines`. È una limitazione autoimposta che
blocca cose che vorremo:

- il badge "N al passe" nella toolbar di *tutte* le sezioni, non solo in Sala
- la notifica al cameriere mentre è in Magazzino o in Comande
- una postazione iPad che fa sala **e** cassa (succederà)

**Struttura giusta:** un `OrderLinesStream` singolo a livello di `AppModel`, con
sottoscrittori multipli (`AsyncStream` broadcast o un `@Observable` store condiviso).
Un canale, N lettori.

### 5.3 `TimelineView(.periodic(by: 1))` ricalcola tutto ogni secondo

`board.tickets`, `board.aggregates`, `board.overview(now:)` sono **computed property**
che riordinano e raggruppano da zero. Dentro un `TimelineView` a 1 Hz vengono
ricalcolate 60 volte al minuto anche se non è cambiato nulla.

**Struttura giusta:** memoizzare `tickets`/`aggregates` su cambio di `lines`, e
isolare in una sottovista minuscola solo ciò che dipende dall'orologio (le etichette
dei minuti). Il resto si ridisegna quando arrivano dati.

### 5.4 Ogni tap in cucina costa due round-trip

`advance(_ line:)` = `advanceLine` + `await load()`. E il Realtime, subito dopo, fa un
altro `load()`. Tap → attesa visibile → doppio refetch.

**Struttura giusta:** update ottimistico locale (`lines[i].status = next`), lascia che
il Realtime confermi, rollback col messaggio d'errore se la RPC fallisce.

### 5.5 Nessun lock sul tavolo

Due camerieri sullo stesso tavolo compongono due bozze e inviano. `order_submissions`
dà idempotenza sul *singolo* invio, non sulla contesa. iPratico assegna i tavoli ai
camerieri.

**Struttura giusta (leggera):** presence via Realtime — "Marco sta prendendo la
comanda al 12" — senza lock duro. Un lock duro in sala fa più danni di un doppione.

---

## 6. Proposte strutturali

Ordinate per rapporto valore/rischio. `S/M/L` = taglia. `[spec]` = era già promesso,
`[nuovo]` = va oltre la spec.

---

### 6.1 `[nuovo]` Design system: da 2 costanti a un sistema di stati — **S, fai prima**

**Problema.** `EMTheme` ha due numeri. I colori che *significano qualcosa*
(`.orange` = occupato, `.blue` = prenotato/al passe, `.green` = libero/ok,
`.purple` = delivery, `WaitLevel.color`, `ExpiryLevel.color`) sono letterali sparsi
in `EMFloorPlanManager`, `EMKitchenDisplay`, `EMInventoryManager`, `App/Sections`.
Il blu significa già tre cose diverse. Nessuna UI nuova può essere coerente da qui.

**Proposta.** Un vocabolario di stato in `EMDesignSystem`, unica fonte di verità:

```swift
// EMDesignSystem/EMStatus.swift
public enum EMStatus: Sendable {
    // sala
    case libero, inServizio, contoRichiesto, daPulire, prenotato
    // produzione
    case calmo, attesa, ritardo
    // canale
    case sala, asporto, delivery
    // esito
    case ok, avviso, errore
}

public extension EMStatus {
    var color: Color { … }                 // unico posto dove esiste un letterale
    var glyph: String { … }                // SF Symbol: mai colore da solo
    var label: LocalizedStringResource { … }
}

public struct EMStatusBadge: View {        // glifo + colore + testo, sempre insieme
    public init(_ status: EMStatus, compact: Bool = false)
}
```

Più: scala tipografica (`EMTheme.Text.ticketTitle/.dishName/.amount`), `EMCard`,
`EMCounterPill`, e un `EMTheme.density` (`.compact/.comfortable/.distance`) che
scala padding e corpo del testo — serve al KDS guardato da 2 metri (§6.4).

**Perché è strutturale.** Il colore da solo non è accessibile (8% dei maschi è
daltonico, e in cucina c'è vapore e riflesso). Accoppiare colore+glifo a livello di
design system rende **impossibile** dimenticarselo in una vista nuova. E l'accento
per ruolo (sala = arancio, cucina = rosso, cassa = verde) fa capire da 3 metri che
device hai in mano.

**Costo.** ~200 righe + sostituzione dei letterali. Nessuna migrazione DB.

---

### 6.2 `[spec]` La mappa deve diventare una mappa — **L, il pezzo grosso**

**Problema.** `FloorPlanView` è una `LazyVGrid(.adaptive(minimum: 140))`: i tavoli
appaiono in ordine di query, non dove sono nella sala. `posX`/`posY` arrivano dal
database e vengono buttati. La spec (§8) dice *"la mappa è la schermata di lavoro
principale"*; il piano 3 prometteva un editor. Non c'è nulla di tutto questo.

Per un ristorante grande, multi-sala, con dehors, la differenza è operativa: un
cameriere nuovo con una griglia deve **tradurre** `B7` in un punto della stanza; con
una mappa lo *vede*.

**Proposta in tre livelli, indipendenti e ordinabili.**

**Livello 1 — canvas runtime (M).** Sostituisci la griglia con un canvas spaziale:

```swift
// EMFloorPlanManager/FloorPlanCanvas.swift
struct FloorPlanCanvas: View {
    let room: Room                       // + width_cm, height_cm
    let tables: [TableStatus]            // posX/posY in cm, rotation, w/h
    let onSelect: (TableStatus) -> Void
    // ScrollView([.horizontal,.vertical]) + MagnifyGesture (0.5×…3×)
    // .containerRelativeFrame per fit-to-room iniziale
    // per tavolo: TableShapeView(shape:, seats:, rotation:) che disegna
    //   il corpo + N sedie calcolate dai posti e dalla forma
}
```

`TableShapeView` è il cuore: da `(shape, seats, w, h)` calcola le posizioni delle
sedie (rettangolo: distribuite sui lati lunghi poi corti; rotondo: angoli uguali sul
cerchio) e le colora con `EMStatus`. Corpo del tavolo bianco, sedie colorate, glifo
al centro, nome sotto — esattamente il pattern iPratico, per le ragioni di §2.1.

Schema minimo (le colonne `pos_x/pos_y/shape` esistono già):

```sql
alter table rooms  add column width_cm  int not null default 800,
                   add column height_cm int not null default 600,
                   add column layout    jsonb not null default '{}';  -- muri/ostacoli
alter table tables add column width_cm  int not null default 80,
                   add column height_cm int not null default 80,
                   add column rotation_deg int not null default 0;
```
<!-- ponytail: sala = rettangolo + lista di ostacoli in jsonb, non poligono CAD.
     Copre il 95% delle piante reali; il poligono si aggiunge se serve davvero. -->

**Livello 2 — editor (M).** Modalità `.editing` **sulla stessa vista** (non una
schermata a parte: la mappa è già lì, si sbloccano i gesti), visibile solo al ruolo
admin: drag con **snap a 25 cm**, rotazione a step di 15°, resize, inspector (nome,
posti, forma), `UndoManager` nativo, salvataggio in batch. Catalogo arredo come in
Hub (`Tavolo 80×120 · 6 posti`, `Banco bar`, elementi non-tavolo: bancone, colonna,
cucina) come *template*, non come entità nuove.

**Livello 3 — dual view (S).** Segmentato `Mappa | Monitor` in cima. Il "Monitor" è
la lista di §2.2: raggruppata per sala, con glifo, coperti, importo corrente e
**timer di permanenza**. La griglia attuale non si butta: diventa il Monitor, che
serve davvero quando devi vedere 60 tavoli o cercarne uno.

**Bonus quasi gratis** dopo il livello 1:
- unione tavoli (§6.6) diventa disegnabile: due tavoli adiacenti con un contorno unico
- "accomoda prenotazione" con un tap sul tavolo (§6.8)
- assegnazione tavolo suggerita dai coperti della prenotazione

---

### 6.3 `[spec]` Cassa completa: preconto, split vero, sconti, documenti — **L**

Oggi `CheckoutView` sa fare: contanti tutto, elettronico tutto, alla romana in N,
riscatto punti, scontrino. Manca tutto il resto di ciò che una cassa italiana fa ogni
sera.

**6.3.1 Preconto (S).** `PrintJob` lo supporta già. Aggiungi il bottone e uno stato:

```sql
alter table orders add column bill_requested_at timestamptz;
```

Il valore vero è che `bill_requested_at` diventa lo **stato tavolo "conto richiesto"**
in mappa (giallo): il cameriere vede da lontano chi ha chiesto il conto. È il glifo
giallo di iPratico.

**6.3.2 Split per consumazione (M) — la funzione promessa e mancante.**

UI: le righe del conto diventano selezionabili; in basso le **parti** come segmenti
(`Parte 1 | Parte 2 | + `), come le tab `U.n` di iPratico ma moderne; ogni riga
mostra a quale parte è assegnata; un indicatore "€ X da assegnare" impedisce di
chiudere con righe orfane. Ogni parte: metodo proprio, anche misto, preconto proprio.

Serve però una decisione **fiscale**, non solo di UI. Oggi `settle()` batte **uno
scontrino per tutto il conto** dopo che i pagamenti sono registrati. Con lo split per
consumazione la prassi italiana è **uno scontrino per pagante**, con le sue righe e
la sua IVA. Quindi:

```sql
create table payment_lines (
  payment_id    uuid not null references payments(id) on delete cascade,
  order_line_id uuid not null references order_lines(id),
  quantity      int  not null check (quantity > 0),   -- una riga qty 3 si divide
  primary key (payment_id, order_line_id)
);
```

e `buildFiscalReceipt` va rifatto da `(bill, payments)` a
`(payment, lines: [BillItem])` → un documento per pagamento. Questo è il vero motivo
per cui vale la pena farlo bene ora: cambiare la firma dopo, con gli scontrini già
in produzione, è molto più costoso.

**6.3.3 Split per importo (S).** Campo importo libero + "il resto a…". Riusa
`payment_lines` vuoto (parte senza righe = quota libera).

**6.3.4 Sconti con permesso (M).** La spec dice "sconti dietro permesso"; oggi esiste
solo il riscatto punti.

```sql
alter table order_lines add column discount_cents int not null default 0;
alter table orders      add column discount_cents int not null default 0,
                        add column discount_reason text,
                        add column discount_by uuid references staff(id);
```

UI: sconto % o € su riga o su conto, **motivazione obbligatoria**, PIN di chi
autorizza se il PIN corrente non ha il permesso (`PinService` c'è già). Lo sconto
deve finire nel documento fiscale come riga di sconto, non come prezzo modificato:
altrimenti l'IVA è sbagliata.

**6.3.5 Tipi di documento (M).** Segmentato `Preconto | Scontrino | Fattura |
Scontrino parlante` come iPratico. Parlante e fattura richiedono
`customers.tax_code` / `vat_number` / `sdi_code`; il Fiscal ePOS-Print XML supporta i
campi cliente. Aggiungi anche il **codice lotteria** (campo cliente, opzionale).

**6.3.6 Reso e annullo (M).** Oggi non si può annullare niente. `payments` non ha
`voided_at`, `orders` non ha uno stato annullato. Un errore in cassa alle 21:30 non
ha rimedio dentro l'app.

```sql
alter table payments add column voided_at timestamptz, add column void_reason text;
```
più il documento di reso via `FiscalRegister` (la RT lo supporta).

**6.3.7 Chiusura fiscale giornaliera (S) — obbligo di legge.** `dailyClose()` è
implementato e irraggiungibile. Serve: bottone in una sezione "Chiusura" del ruolo
cassa, con riepilogo (incasso per metodo, n. documenti, sconti, annulli), conferma, e
registrazione dell'esito. Meglio ancora: promemoria se non è stata fatta.

---

### 6.4 `[spec]` KDS: chiudere il piano 4 e fare meglio di Cook — **M**

Il nostro KDS ha già la cosa che a Comanda Assistant manca (barra d'insieme) e che
Cook ha. Ma il piano 4 prometteva quattro cose che non ci sono, e ce ne sono altre
due che possiamo fare meglio di iPratico.

**6.4.1 La vista aggregata deve agire (S).** Aggiungi `onAdvance` a
`KitchenAggregateBoard`: il friggitore tocca "8 × Patatine" e le marca. Tecnicamente
tocca N righe di M ordini diversi → serve una RPC batch, non N chiamate:

```sql
create or replace function advance_lines(ids uuid[], to_status text) …
```

Con uno stepper "pronte 5 di 8" per il caso reale in cui esci in due tempi.

**6.4.2 Richiamo portata (M) — "via i secondi del 12".** Promesso in §8 e nel piano
4, assente. È la funzione che distingue un KDS da ristorante da un KDS da fast food.

```sql
alter table order_lines add column held boolean not null default false,
                        add column called_at timestamptz;
```

Flusso: la comanda parte tutta insieme (la cucina *vede* tutto il tavolo — informazione
preziosa: sa cosa arriva dopo), ma le portate > 1 nascono `held = true` e in KDS
stanno in una zona "in attesa" grigia sotto la portata corrente. Il cameriere tocca
"Via la 2ª" sul tavolo → `called_at = now()`, `held = false` → la portata sale nella
zona attiva con un lampeggio e un suono. Il timer di quella portata parte **dal
richiamo**, non dall'invio: altrimenti l'escalation cromatica è tutta rossa e falsa
(problema che oggi abbiamo già, senza accorgercene).

**6.4.3 Filtro di stato e canale (S).** Segmenti `Tutte | Nuove | In corso | Pronte`
come Cook, più filtro canale. Un cuoco che vuole vedere solo il nuovo, oggi non può.

**6.4.4 Undo (S).** Né noi né iPratico ce l'abbiamo, ed è l'errore più frequente in
cucina (dita bagnate, tap sbagliato). `LineStatus` ha solo `.next`: aggiungi
`.previous` e un "Annulla" contestuale di 5 secondi sulla riga appena toccata.
**Questo è un vantaggio competitivo gratis.**

**6.4.5 Coda programmata (M).** Promessa nel piano 4. Gli ordini delivery con orario
futuro arrivano già (`EMDeliverect`) e oggi finiscono nel mucchio. Serve una sezione
"Programmati" con il countdown all'ora di ritiro e la risalita automatica in coda
quando entra nella finestra di preparazione.

**6.4.6 Suono e leggibilità seri (S).** Oggi: `AudioServicesPlaySystemSound(1007)`,
uguale per tutto, e **muto se l'iPad è in silenzioso** — cioè in cucina, sempre.
Serve: `AVAudioSession` categoria `.playback` (suona anche in silenzioso), suono
distinto per nuovo ordine / richiamo portata / ritardo, volume e on/off
configurabili, ripetizione se un ticket resta non toccato oltre soglia.

E un tema apposta: **KDS scuro, alto contrasto, corpo grande** con
`EMTheme.density = .distance`. iPratico Cook è bianco con testo piccolo: bello in uno
screenshot, faticoso a 2 metri con il vapore. Qui possiamo fare meglio, non uguale.

---

### 6.5 `[nuovo]` Presa comanda: togliere tap — **M**

**Problema.** Oggi *ogni* piatto apre `DishConfigurationView` in sheet. Aggiungere
tre birre = 3 sheet, 3 conferme, 3 dismiss. iPratico aggiunge al tap e apre il
dettaglio solo se serve.

**Proposta.**
1. **Tap = aggiungi 1 con i default.** La sheet si apre solo se il piatto ha varianti
   *obbligatorie*. Long-press (o il badge "⋯" nell'angolo della tile) apre sempre il
   configuratore.
2. **Moltiplicatore.** Un chip `×2 ×3 ×5` accanto alla griglia: premi `×3`, poi tocca
   la birra. È il pattern cassa classico e taglia i tap sui giri di bevande.
3. **Coperti espliciti all'apertura del tavolo (obbligatorio).** Oggi
   `covers: table.covers ?? table.seats` *inventa* il dato, e da lì passano il
   coperto in conto e ogni statistica per-persona. Un passo secco con un tastierino
   numerico all'apertura, con `seats` come default proposto.
4. **Invio per corsa** (`Invia Corsa` di iPratico) oltre all'invio totale: si accoppia
   con `held` di §6.4.2 — invii tutto, la cucina lavora la prima e tiene le altre.
5. **Griglia a pagine invece che scroll continuo** (opzione): la memoria motoria dei
   camerieri funziona per posizione.
6. **Foto sui piatti: opzionali, spente di default per lo staff.** Servono al
   self-ordering, non a un cameriere che conosce il menù; occupano lo spazio che a
   lui serve per avere più piatti a schermo. `menu_items.image_url` + `AsyncImage`
   con cache, e un interruttore per postazione. *Qui non copiamo iPratico: la loro
   griglia fotografica è pensata anche per Menu/Kiosk.*
7. **Presence sul tavolo** (§5.5): "Marco sta prendendo la comanda".

Non proposto: **listino multiplo** (`LISTINO 1/2`). È un `menu_prices` in più e una
scelta in cassa; serve solo se il locale ha davvero prezzi diversi per sala/orario.
Da chiedere al titolare prima di scriverlo.

---

### 6.6 `[spec]` Unione e divisione tavoli — **M**

Promesso in §8, assente del tutto. La comitiva da 10 su due tavoli da 6 e da 4 è la
normalità in un ristorante grande, e oggi produce due conti da riconciliare a mano.

```sql
alter table tables add column merged_into uuid references tables(id);
```

Il tavolo assorbito punta al principale: un solo ordine, coperti sommati, in mappa un
contorno unico intorno ai due (facile una volta che la mappa è spaziale — §6.2), e
"Separa" li riporta indietro. Vincolo: si uniscono solo tavoli **senza** conto aperto,
oppure si trasferiscono le righe (operazione registrata, non silenziosa).

---

### 6.7 `[nuovo]` Report: dove possiamo battere iPratico Cloud — **M**

**Problema.** `IncassoView` mostra un numero: l'incasso di oggi. Il titolare non ha
nient'altro. iPratico ha un prodotto intero (Cloud) per questo.

**Proposta.** Una sezione `Report` per il ruolo admin, tutta su viste SQL + Swift
Charts (zero dipendenze):

- incasso giorno/settimana/mese con confronto sul periodo precedente
- scontrino medio, coperti, **incasso per coperto**
- mix canali (sala / asporto / delivery) — il donut di iPratico
- top e **flop** prodotti (i flop nessuno li mostra, e sono quelli da togliere dal menù)
- per cameriere: coperti serviti, scontrino medio, sconti concessi
- per reparto: pezzi prodotti, e **tempo medio di preparazione** (`created_at` →
  `pronta`, dati che il KDS già scrive)
- **tempi per fascia oraria**: dove si rompe il servizio
- turnover tavolo: durata media per sala e per fascia
- storico chiusure fiscali

Le prime tre righe sono `IncassoView` fatto bene. **Le due sui tempi di preparazione
sono qualcosa che iPratico Cloud non mostra**: sono i dati che il KDS produce e che
nessuno guarda. È il posto più promettente per superare il concorrente invece di
inseguirlo.

Estendi anche `SalaWidget`: incasso, coperti, tavoli occupati in Home Screen /
StandBy.

---

### 6.8 `[spec]` Chiudere l'anello prenotazioni ↔ sala — **S**

La mappa mostra `reservedAt`/`reservedName` ma non fa niente: per accomodare devi
andare in Agenda e fare uno swipe. La spec §5 flusso 5 dice *"all'arrivo un tap
collega la prenotazione al tavolo e apre il servizio"*. `seat_reservation` esiste già
in Postgres.

Tap su un tavolo prenotato → foglio "Accomoda *Rossi*, 4 coperti, 20:30" → conferma →
`seat_reservation` + apertura comanda con i coperti **della prenotazione** (che risolve
anche §6.5.3 per i prenotati). Più: badge "prenotato tra 20 min" con soglia
configurabile, e no-show automatico proposto dopo N minuti.

---

### 6.9 `[nuovo]` Ruoli e notifiche: far arrivare l'informazione alla persona — **M**

**6.9.1 Permessi troppo stretti (XS, fai subito).**
`forRole(.cucina) = [.cucina]`: la cucina non può segnare esaurito, cioè la metà di
ritorno del flusso 2 esiste solo via Siri. `forRole(.cassa)` non include `.sala`: il
cassiere non vede la mappa e apre i conti da una lista piatta, mentre in iPratico Eat
la cassa **ha** la mappa (tab `Tavoli`). Due righe:

```swift
case .cassa:  [.sala, .incasso, .conti, .agenda, .clienti]
case .cucina: [.cucina, .menu, .cerca]      // menù in sola lettura + esaurito
```

**6.9.2 Notifiche push vere (M).** Oggi il "piatto pronto" arriva solo se la vista
Sala è aperta in primo piano. Se il cameriere è in Comande, o ha l'app in background,
non arriva niente. iPratico manda una push (`cook-ipad-4`).

Serve: `devices.push_token`, chiave APNs `.p8`, una Edge Function su
`order_lines.status = 'pronta'` che manda al device del `waiter_id` della riga, e
`UNUserNotificationCenter` lato app. Con l'osservatore condiviso di §5.2, in più:
badge "N al passe" nella toolbar di *ogni* sezione, e una Live Activity per il
cameriere con i piatti in attesa al passe.

**6.9.3 Densità per ruolo (S).** Le quattro facce oggi differiscono solo per elenco
di sezioni. Ma un iPhone in mano a un cameriere in movimento e un iPad fisso in cassa
vogliono densità diverse: `EMTheme.density` per ruolo (§6.1), target di tocco più
grandi in sala, più informazione per schermo in cassa e admin.

---

### 6.10 `[nuovo]` Robustezza: le tre cose che si rompono in servizio — **M**

1. **Realtime che patcha invece di rifare** (§5.1) + **osservatore condiviso** (§5.2)
   + **update ottimistico** (§5.4). Insieme: meno latenza per tap, meno traffico,
   e la possibilità di avere più consumatori dello stesso stream.
2. **Coda offline visibile ovunque.** Il badge "Offline — N comande in attesa" sta
   solo in `SalaHomeView`. Se sei in un'altra sezione non lo vedi. Va nello shell.
   E la coda oggi è FIFO senza riconciliazione (dichiarato `ponytail:` in spec §3):
   se l'offline si rivela frequente, la decisione da rivedere è quella, non il badge.
3. **Errori hardware che non si perdono.** `SalaHomeView` mostra un banner con
   "Ristampa"; buono. Ma se il cameriere lascia la vista, l'errore svanisce. Serve un
   registro "stampe fallite" per postazione, con ristampa differita: una comanda non
   stampata è un piatto che non esce.

---

## 7. Cosa NON copiare da iPratico

Il rischio di un'analisi come questa è copiare anche gli errori.

| Loro scelta | Perché no per noi |
|---|---|
| 8 app separate | una sola app per ruolo è già meglio: un binario, un aggiornamento, nessun sync tra app |
| Hub come app a parte per la mappa | l'editor va **nella** mappa, in modalità admin: la mappa è già lì |
| KDS bianco con testo piccolo | in cucina serve scuro, grande, alto contrasto (§6.4.6) |
| Colonne KDS tagliate a metà sul bordo | colonne adattive con conteggio configurabile (1–8), nessuna card mozzata |
| Timer `05:00` ambiguo nei ticket | dire sempre *cosa* misura: "in attesa da 5m", non "05:00" |
| UI cassa a gradienti grigi, tab `U.1/U.2` | la nostra `List` è più leggibile: aggiungere le funzioni, non lo stile |
| Griglia foto per lo staff | le foto servono al cliente; al cameriere serve densità (§6.5.6) |
| "Chiedi a Eat" / AI sui KPI | per un locale, ricerca + Siri intents (già fatti) coprono il bisogno |
| Multi-sede, licensing, onboarding | fuori scope dichiarato, e resta fuori |
| Self-order / Kiosk / QR pay | fuori scope (spec §12) — ma `orders.channel` è già pronto se il titolare li chiederà |

---

## 8. Sequenza proposta

Ogni riga è consegnabile e verificabile da sola.

| # | Intervento | Taglia | Perché in questo punto |
|---|---|---|---|
| 1 | §6.1 design system + §6.9.1 permessi ruoli | S | fondamenta di tutto il resto; i permessi sono due righe che chiudono un buco della spec |
| 2 | §6.3.1 preconto · §6.3.7 chiusura giornaliera · §6.4.1 aggregata attiva · §6.4.4 undo | S | quattro buchi imbarazzanti, costo minimo, uno è un obbligo di legge |
| 3 | §6.3.2/3/4 split per consumazione + importo + sconti (con `payment_lines`) | L | il documento fiscale per parte va deciso **prima** che gli scontrini siano in produzione |
| 4 | §6.2 livello 1: canvas mappa spaziale | M | sblocca unione tavoli, accomoda-dalla-mappa, stati ricchi |
| 5 | §6.4.2 richiamo portata + `held` · §6.4.3 filtri · §6.4.6 audio e tema cucina | M | completa il piano 4; il richiamo portata è la funzione più sentita in cucina |
| 6 | §6.5 presa comanda: 1-tap, moltiplicatore, coperti espliciti, invio per corsa | M | si appoggia su `held` del punto 5 |
| 7 | §6.2 livello 2+3: editor e dual view · §6.6 unione tavoli · §6.8 accomoda dalla mappa | M | tutti figli del canvas |
| 8 | §5.1/5.2/5.4 realtime condiviso, patch, ottimistico · §6.10 robustezza | M | prima che il numero di device renda il problema visibile |
| 9 | §6.9.2 push APNs + Live Activity | M | richiede l'osservatore condiviso del punto 8 |
| 10 | §6.7 report + widget · §6.3.5/6 documenti e reso | M | il valore per il titolare, quando l'operativo è solido |

**Se dovessi scegliere tre cose e basta:** il punto 2 (quattro buchi a costo quasi
zero, uno legale), il punto 3 (la cassa è metà del prodotto e oggi è a metà), il
punto 4 (la mappa è *la* schermata di lavoro secondo la nostra stessa spec, e non
esiste).

---

## Appendice A — schermate iPratico analizzate

| File | Prodotto | Cosa mostra |
|---|---|---|
| `as/cook-ipad-1.jpg` | Cook | vista ticket: canali, corse, timer, filtri stato |
| `as/cook-ipad-2.jpg` | Cook | Multi View aggregata per categoria, varianti come sotto-righe |
| `as/cook-ipad-3.jpg` | Cook | Vista Rapida due colonne New/Ready |
| `as/cook-ipad-4.jpg` | Eat + Waiter | cassa iPad (griglia + conto + tab documento) e push "pronto" |
| `as/cook-ipad-5.jpg` | Cook | comandi vocali ("Ordine uno pronto") |
| `as/waiter-ipad-1.jpg` | Waiter | **Monitor tavoli**: glifi, coperti, importi, timer permanenza |
| `as/waiter-ipad-2.jpg` | Waiter | **Mappa tavoli**: muri, porte, sedie colorate |
| `as/waiter-ipad-3.jpg` | Waiter | presa comanda: corse, invio per riga/corsa/ordine, listino |
| `as/waiter-ipad-4.jpg` | Waiter | anagrafica clienti |
| `as/hub-ipad-1.jpg` | Hub | editor perimetro con misure in metri |
| `as/hub-ipad-2.jpg` | Hub | aree e stanze come poligoni colorati |
| `as/hub-ipad-3.jpg` | Hub | catalogo arredo con dimensioni reali e coperti |
| `as/hub-ipad-4.jpg` | Hub | gestione piani (Piano terra / Giardino) |
| `as/pospro-ipad-1.jpg` | POS PRO | barra contesto operatore/cliente/listino, tab TASTIERA/CATEGORIE/CONTI/PAGAMENTI |
| `as/pospro-ipad-3.jpg` | POS PRO | separa conto, alla romana, accorpa/separa, stampa tutto |
| `shots/ipratico_mappa_tavoli.jpg` | Eat | mappa in uso su iPad, tab bar Cassa/Tavoli/Clienti/Prenotazioni/Notifiche |
| `shots/ipratico_cook_sala_cucina.png` | tutti | composito cassa + KDS + waiter + menu |
| `shots/ipratico_cloud_dashboard.webp` | Cloud | dashboard KPI (senza tempi di preparazione) |
