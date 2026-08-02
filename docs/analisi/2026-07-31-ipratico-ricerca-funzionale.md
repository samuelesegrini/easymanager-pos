# iPratico — ricerca funzionale profonda

Data: 2026-07-31 · Terzo documento della serie. I primi due (`2026-07-30-analisi-ipratico-eat.md`,
`2026-07-30-ipratico-vs-easymanager.md`) partivano da screenshot e da lettura del nostro codice.
Questo parte da **fonti operative**: il knowledge base di assistenza, le descrizioni App Store
integrali di tutte e 8 le app della suite, le recensioni reali e la stampa di settore.

Serve a rispondere a una domanda diversa dalle prime due: *quali funzioni hanno, che noi non
avevamo nemmeno immaginato di dover avere?*

---

## 0. Fonti e metodo

| Fonte | Cosa ha dato | Affidabilità |
|---|---|---|
| [KB assistenza iPratico EAT](https://assistenza.intraweb.it/portal/it/kb/ipratico-eat) (concessionario Intraweb, 13 sezioni) | I **titoli degli articoli sono l'elenco delle funzioni realmente usate dai ristoratori**, con le etichette UI vere in maiuscolo | Alta — è documentazione d'uso, non marketing |
| Descrizioni App Store integrali (iTunes lookup API, 8 app) | Feature list per app, incluse viste KDS non mostrate sul sito | Alta — testo del produttore, ma promozionale |
| Recensioni App Store + ricerca web | Punti deboli reali, rating 3,3/5 su 52 recensioni per POS PRO | Media — campione piccolo, ma i difetti citati sono specifici |
| [HorecaNews su partnership Webidoo](https://horecanews.it/ipratico-e-webidoo-insieme-per-portare-lai-nel-marketing-della-ristorazione) (HOST 2025) | Direzione strategica AI | Media |
| YouTube | **Niente.** 7 video, tutti promozionali, i transcript sono bloccati dalla firma sui `timedtext`. Vicolo cieco, lo dico per non farlo rifare | — |

Il KB è la fonte che è valsa la ricerca. Un articolo intitolato *«Come fare un sospeso con
iPratico Eat»* dice due cose che il sito non dice: che la funzione esiste, e che è abbastanza
non-ovvia da meritare una guida.

---

## 1. Le funzioni che non sapevamo di dover avere

Ordinate per quanto ci fanno male. Ognuna è una cosa che un ristorante italiano fa **tutti i
giorni** e che oggi easymanager non sa fare.

### 1.1 Il conto sospeso — il buco più grosso

**Cosa fa iPratico.** Il KB ha una catena completa: *«Come fare un sospeso»*, *«Come fare sconto
su sospesi»*, e il richiamo con le etichette esatte: `CLIENTI` → seleziona cliente →
`ADDEBITI - SOSPESI` → selezioni le voci → paghi scegliendo tipo documento e metodo.

**Cos'è davvero.** Il conto lasciato aperto in capo a una persona, non a un tavolo. L'habitué che
mangia e «segna», il rappresentante che passa venerdì, il tavolo di lavoro che paga a fine mese.
In un ristorante grande non è un caso limite: è una fetta di fatturato che oggi vive su un
quaderno.

**Dove ci rompe.** Il nostro modello lega il pagamento all'ordine e l'ordine al tavolo. In
`orders` non esiste uno stato «chiuso ma non incassato», e il tavolo si libera solo quando tutte
le righe risultano pagate (spec §5, flusso 3). Un sospeso oggi o tiene il tavolo occupato per
sempre, o sparisce dai conti.

**Proposta.**
```sql
-- 00014_sospesi.sql
alter table orders add column settled_customer_id uuid references customers(id);
-- un ordine "sospeso" è chiuso (closed_at valorizzato), senza payments che coprano il totale,
-- e con settled_customer_id valorizzato. Nessuno stato nuovo: è la combinazione che lo definisce.

create view customer_open_balance as
select c.id as customer_id, c.name,
       sum(ol.qty * ol.unit_price_cents) filter (where ol.status <> 'annullata') as charged_cents,
       coalesce(sum(p.amount_cents), 0) as paid_cents,
       sum(...) - coalesce(sum(p.amount_cents), 0) as balance_cents,
       min(o.closed_at) as oldest_at
from customers c
join orders o on o.settled_customer_id = c.id
...
having sum(...) > coalesce(sum(p.amount_cents), 0);
```
Swift: `CheckoutModel` guadagna un metodo `sospendi(su customer: Customer)` accanto a
`incassa(...)`; `ClientiView` guadagna una sezione «Da saldare» con il saldo e un tap che apre
il checkout sull'insieme degli ordini aperti di quel cliente.

**Costo**: M. **Impatto**: alto. È l'unica funzione di questo elenco che oggi obbliga il locale
a tenere un registro parallelo.

---

### 1.2 Listini multipli e cambio listino al volo

**Cosa fa iPratico.** Dalla descrizione App Store: *«listini prezzo (colazione, aperitivo, pranzo
e cena etc.) oppure listini delivery e takeaway attivabili in ogni momento»*. Il KB conferma
l'uso quotidiano con due articoli: *«Cambiare listino con iPratico Eat»* e *«Modificare un
listino»*.

**Dove ci rompe.** `menu_items.price_cents` è **uno**. Un locale che fa aperitivo a prezzo
diverso dalla cena, o che deve caricare il 15-20% sul delivery per assorbire la commissione del
marketplace, oggi non può. E il delivery lo abbiamo in v1 (spec §9): stiamo per mandare in
produzione un canale che vende al prezzo sbagliato.

**Proposta.** Non un sistema di listini generico — un `price_list_id` sull'ordine e una tabella
di override:
```sql
create table price_lists (
  id uuid primary key default gen_random_uuid(),
  name text not null,                    -- 'Pranzo', 'Cena', 'Delivery'
  channel order_channel,                 -- se valorizzato, è il listino di default di quel canale
  active_from time, active_to time,      -- fascia oraria; null = sempre
  weekdays int[] ,                       -- null = tutti
  is_default boolean not null default false
);
create table price_list_items (
  price_list_id uuid references price_lists(id) on delete cascade,
  menu_item_id uuid references menu_items(id) on delete cascade,
  price_cents int not null,
  primary key (price_list_id, menu_item_id)
);
```
Regola di risoluzione, una sola funzione, testabile:
`effective_price(item, listino) = coalesce(override, menu_items.price_cents)`.
Il listino si sceglie: dal canale per delivery/asporto, dall'orario in sala, e a mano con un
picker in cima alla presa comanda (che è esattamente ciò che l'articolo «Cambiare listino»
documenta). L'ordine **congela** `price_list_id` all'apertura: cambiare listino a metà servizio
non deve riprezzare i tavoli già seduti.

**Costo**: M. **Impatto**: alto, e **bloccante per il delivery**.

---

### 1.3 Menù composto — il pattern che dimezza i tap

**Cosa fa iPratico.** *«Crea un menù composto rapido (poke, piadina) per avere già una serie di
prodotti standard all'interno dell'area ordini e velocizzare la presa comanda.»*

**Cos'è.** Un prodotto che è un **percorso guidato**: scegli la base, poi N ingredienti da un
gruppo, poi la salsa. Non è una variante (scelta piatta su un piatto), è una composizione con
regole di cardinalità. Vale per poke e piadine, ma anche per il menù fisso a prezzo unico
(primo + secondo + caffè) e per il menù di lavoro — cose che un ristorante grande fa a pranzo.

**Dove ci rompe.** `OrderDraft` conosce piatto + varianti + nota. Un menù di lavoro oggi si batte
come tre righe scollegate a prezzo pieno, e il conto è sbagliato.

**Proposta.** Un livello sopra le varianti, non dentro:
```sql
create table combo_groups (
  id uuid primary key, menu_item_id uuid references menu_items(id), -- il "contenitore"
  name text not null,                    -- 'Base', 'Ingredienti', 'Salsa'
  min_choices int not null default 1, max_choices int not null default 1,
  sort int not null default 0
);
create table combo_options (
  group_id uuid references combo_groups(id) on delete cascade,
  menu_item_id uuid references menu_items(id),  -- l'ingrediente è un piatto vero: ha reparto e ricetta
  price_delta_cents int not null default 0
);
```
Il valore di far puntare le opzioni a `menu_items` veri: **lo scarico di magazzino per ricetta e
il routing per reparto continuano a funzionare senza toccarli**. Una piadina composta genera le
sue righe figlie con `parent_line_id`, e il KDS le mostra rientrate sotto la riga padre — che è
esattamente come Cook mostra le varianti nella Multi View.

**Costo**: L. **Impatto**: alto se il locale fa pranzo di lavoro o formule; nullo se non le fa.
**Da decidere col titolare prima di scrivere una riga.**

---

### 1.4 Parcheggia / richiama scontrino

**Cosa fa iPratico.** *«Parcheggiare uno scontrino / Richiamare uno scontrino»*, più *«Svuotare
uno scontrino»*.

**Cos'è.** Al banco: stai battendo, arriva qualcuno che vuole solo il caffè, metti da parte il
conto in corso, incassi il veloce, riprendi. Senza tavolo di mezzo.

**Dove ci rompe.** Il nostro checkout è sempre legato a un `order` legato a un `table`. Il banco
puro non ha un posto dove stare.

**Proposta lazy.** Non serve un'entità nuova: serve permettere `orders.table_id = null` con
`channel = 'banco'`, e una barra in cima alla cassa con i conti parcheggiati (max 4-5, sono
sempre pochi). Il preconto già esistente diventa lo strumento di parcheggio.

**Costo**: S. **Impatto**: medio — dipende se c'è servizio al banco.

---

### 1.5 Le micro-scorciatoie della cassa che fanno la differenza in servizio

Quattro articoli del KB, tutti su gesti da un secondo:

| Funzione iPratico | Gesto | Da noi |
|---|---|---|
| *«Impostare velocemente quantità»* | long-press sul prodotto → digiti il numero → `X` | tap ripetuti sul `+` (bottoni da ~22pt, sotto il minimo HIG) |
| *«Prezzare velocemente un prodotto»* | long-press → digiti il prezzo → `€` | impossibile |
| *«Cambiare nome di un prodotto per una battuta singola»* | override del nome sulla riga | impossibile |
| *«Aggiungere variante personalizzata»* | variante ad-hoc non a catalogo | solo varianti a catalogo + nota libera |

Le ultime tre sono la stessa cosa vista da tre lati: **la riga d'ordine deve poter divergere dal
catalogo**. Il piatto fuori menù, lo sconto sul singolo pezzo, la richiesta strana. Oggi la
nostra unica valvola è la nota libera, che però non entra nel conto e non arriva al prezzo.

**Proposta.** Tre colonne nullable su `order_lines` — `name_override text`,
`unit_price_override_cents int`, `custom_variant text` — con la regola che il prezzo override
richiede permesso (come lo sconto) e viene firmato con lo `staff_id`. Zero tabelle nuove.
Il long-press sulla cella prodotto apre un piccolo foglio con i tre campi.

**Costo**: S. **Impatto**: alto in servizio, e costa pochissimo. **È il primo da fare di questa
lista.**

---

### 1.6 Coperto per sala

*«Come associare ad una sala un costo di coperto di default»*. Banale, e ce lo siamo persi:
`rooms.cover_charge_cents`, applicato in automatico all'apertura tavolo moltiplicato per i
coperti, storicizzato sull'ordine così non cambia retroattivamente. Il dehors può avere un
coperto diverso dalla sala. **Costo: XS.** Va fatto e basta.

---

### 1.7 Documenti fiscali: non basta batterli, bisogna vederli

**Cosa fa iPratico.** Sezione dedicata con *«oggi, ultima settimana, ultimo mese»*, resi merce,
report, e — la parte che conta — *«controlla il corretto esito dell'invio all'AdE»*. Più due
articoli specifici: *«COME EMETTERE FATTURA SPLIT PAYMENT (SCISSIONE DEI PAGAMENTI)»* e *«Come
effettuare un reso merce»*.

**Dove ci rompe.** `EMEpsonEPOS` sa **emettere**. Non esiste da nessuna parte:
- un registro dei documenti emessi consultabile (oggi c'è solo `payments.fiscal_doc_number`);
- il reso merce (che fiscalmente è un documento, non un `delete`);
- la fattura, quindi nemmeno la scissione dei pagamenti;
- un posto dove si veda se la trasmissione telematica è andata a buon fine.

Quest'ultimo punto è quello serio: **una RT che non trasmette è un problema con l'Agenzia delle
Entrate che ti accorgi settimane dopo.** Il KB di iPratico ha una sezione intera chiamata
`AGENZIA DELLE ENTRATE`, il che dice quanto spesso il tema si presenta.

**Proposta.**
```sql
create table fiscal_documents (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('scontrino','fattura','reso','preconto')),
  order_id uuid references orders(id),
  parent_document_id uuid references fiscal_documents(id),  -- il reso punta all'originale
  doc_number text, doc_date date, total_cents int not null,
  transmission_status text not null default 'sconosciuto'
     check (transmission_status in ('sconosciuto','ok','errore')),
  transmission_detail text, raw_response xml,
  created_at timestamptz not null default now(), staff_id uuid references staff(id)
);
```
`FiscalOutcome` in `EMHardwareKit` guadagna l'esito di trasmissione (la FP Epson lo restituisce
nella risposta XML: oggi lo buttiamo). Una `DocumentiView` in admin con i tre filtri temporali e
un badge rosso sui documenti in errore.

**Costo**: L (il reso e la fattura sono lavoro vero). **Impatto**: alto — è l'unica voce di
questo documento che ha conseguenze legali.

---

### 1.8 Cook ha cinque viste, non tre

La nostra spec (§12) ne aveva censite tre. La descrizione App Store ne elenca cinque:

1. **Vista Standard** — a ticket, tavolo/delivery/takeaway
2. **Vista Rapida** — due colonne New/Ready, aggregato per prodotto *(verificata nello screenshot)*
3. **Multi-view** — per ruoli in cucina, aggregata per categoria, **con le varianti come
   sotto-righe** *(verificata: «Patatine fritte → Dimensioni Medie / Grandi / Piccole»)*
4. **Calendario** — *«organizza a calendario il planning degli ordini futuri, con le materie
   prime necessarie alla produzione»*
5. **Vista ordine self** — *«organizza la preparazione in base all'orario o alle categorie»*

La n. 4 è quella interessante e non l'avevamo vista: **il KDS che guarda avanti**. Non «cosa devo
cucinare adesso» ma «cosa devo aver preparato per stasera, e quindi cosa devo tirare fuori dal
frigo». Per un ristorante con banchetti, catering o delivery programmato è la funzione che
giustifica il monitor. Da noi la coda «ordini programmati» è citata nella spec §8 ma non c'è.

**Proposta.** Non una quarta vista: un **segmento «Domani»** nella barra di riepilogo del KDS che
già proponiamo, che legge gli ordini con `scheduled_for > now()` e li aggrega per prodotto e per
fascia oraria. Il collegamento con le materie prime lo abbiamo già gratis dalle `recipe_items`:
`SUM(qty * recipe.qty) GROUP BY product` = la lista della spesa di domani. **Costo**: M.
**Impatto**: alto se c'è delivery programmato, nullo altrimenti.

---

### 1.9 Statistiche consumi per cliente

Il KB ha *«Statistiche consumi»* nella sezione Clienti, accanto a *«Fidelity card»*. Da noi il
cliente ha nome, contatto, tessera e saldo punti — nessuna storia. Sapere che il tavolo 12 è un
cliente che viene ogni giovedì e prende sempre lo stesso vino è il presupposto di qualunque cosa
si voglia fare dopo (upselling, recupero, prenotazione prioritaria).

**Proposta lazy**: una vista `customer_stats` (visite, scontrino medio, ultimi 5 piatti, ultima
visita) e una sezione nella scheda cliente. Nessuna tabella nuova, solo aggregazione su
`payments` + `order_lines`. **Costo**: S.

---

## 2. Quello che iPratico ha e noi facciamo bene a non copiare

Il documento precedente aveva già una lista; questa ricerca ne conferma una parte e ne aggiunge.

- **Otto app separate.** Eat, Waiter, Cook, Hub, Menu, Kiosk, Cloud, Digital Tip. Otto binari
  App Store, otto onboarding, otto aggiornamenti da tenere allineati. La nostra scelta di una
  app che cambia faccia in base al ruolo della postazione resta giusta — e la ricerca la
  rafforza: **Hub esiste solo perché Eat non sa disegnare la propria mappa.** Noi possiamo mettere
  l'editor dentro la sezione admin e risparmiare un'app intera.
- **Comandi vocali per la presa comanda.** «Ordini tramite comandi vocali» con Siri è in cima
  alla descrizione di Eat dal 2019. In un ambiente con rumore di sala e cucina è marketing.
  I nostri 4 App Intent (ricerca menù, esaurito, disponibilità tavoli, incasso) sono query brevi
  a mani occupate: quello è l'uso giusto della voce.
- **iPratico AI / partnership Webidoo** (HOST 2025): promozioni mirate, gestione recensioni
  post-ordine, post social automatici. È marketing per catene. La spec §1 esclude l'AI e fa bene.
  L'unica cosa che vale è *«Chiedi a Eat qual è il tuo prodotto più venduto nell'ultimo mese»* —
  ma quella è una query, e con i report della proposta §1.7 del documento precedente il titolare
  ha la risposta guardando, senza chiedere.
- **Multi-sede, licensing, kit hardware bundle.** Non siamo un prodotto.

---

## 3. Cosa dicono i ristoratori — e cosa ce ne facciamo

iPratico POS PRO: **3,3/5 su 52 recensioni**. Le positive lodano velocità e cloud realtime
(«non si blocca MAI», «il CLOUD funziona in realtime»). Le negative sono più istruttive:

> «l'aggiornamento risolve un problema e ne crea altri dieci»

> «la fidelity non la puoi fare dalla cassa ma da pc quindi è improponibile per chi lavora»

> «l'assistenza… la maggior parte delle volte non sono in grado di risolvere il problema»

La seconda è la più utile e la incrocio con una cosa che nel nostro codice è vera **oggi**:
`MenuListView` si dichiara in sola lettura nel suo stesso commento («Il menù in sola lettura…
per battere un piatto o segnarlo esaurito si resta nella presa comande e nelle scorciatoie
Siri»). Cambiare un prezzo, correggere un nome, aggiungere un piatto oggi si fa **solo in SQL**.
Il KB di iPratico, al contrario, ha *«Creare un prodotto»* e *«Creare una categoria»* nella
sezione **cassa** — cioè: si fanno dal posto di lavoro, in servizio, non da un backoffice.

È lo stesso difetto per cui i loro utenti li insultano, e ce l'abbiamo in forma peggiore.
**L'editor di menù non è una funzione admin nice-to-have: è la cosa che rende il gestionale
usabile senza di me.** Se questa lista avesse una sola voce, sarebbe questa.

Sulla prima citazione («un aggiornamento ne rompe dieci»): la nostra difesa è la copertura di
test sui flussi vitali che la spec §11 già chiede. Vale la pena aggiungere che una regressione
sul fiscale o sullo scarico magazzino non deve poter passare — sono i due punti dove l'errore
non si vede subito e si paga dopo.

---

## 4. Come si incastra con le due analisi precedenti

Questo documento **non sostituisce** niente: aggiunge una dimensione (funzioni di dominio
scoperte dalle fonti operative) alle due già coperte (UI dagli screenshot, architettura dal
codice). La priorità combinata:

| # | Cosa | Costo | Da dove viene |
|---|---|---|---|
| 1 | **Info.plist: ATS + NSLocalNetworkUsageDescription + NSBonjourServices** | XS | doc 2 §2.1 — *la stampa LAN non funziona su device reale* |
| 2 | **Config Supabase da build settings, non da `ProcessInfo`** | XS | doc 2 §2.2 — *TestFlight punta a 127.0.0.1* |
| 3 | **Editor di menù** | L | doc 2 §F + qui §3 — *senza, il locale non è autonomo* |
| 4 | Override di riga (nome/prezzo/variante ad-hoc) + quantità rapida | S | **qui §1.5** |
| 5 | Coperto per sala | XS | **qui §1.6** |
| 6 | `EMStatus`: vocabolario unico di stati + token colore | S/M | doc 1 §6.1, doc 2 §E |
| 7 | Listini multipli | M | **qui §1.2** — *bloccante per delivery* |
| 8 | Conto sospeso | M | **qui §1.1** |
| 9 | Registro documenti fiscali + reso | L | **qui §1.7** |
| 10 | Report giornaliero (timestamp di stato + viste) | L | doc 2 §F |

Le prime due sono di mezz'ora e senza di esse il go-live non esiste. Dalla terza in poi è
prodotto.

## 5. Domande aperte per il titolare

Tre di queste proposte hanno costo alto e valore che dipende interamente da come lavora il
locale. Non le scriverei senza risposta:

1. **Menù composto** (§1.3) — si fa pranzo di lavoro / formule / poke-style? Se no, salta: è L
   di lavoro per zero.
2. **Vista calendario KDS** (§1.8) — c'è delivery programmato, banchetti, catering? Se il
   delivery è solo «arriva ora, cucina ora», non serve.
3. **Servizio al banco** (§1.4) — esiste un banco che incassa senza tavolo? Se no, il parcheggio
   scontrino non serve.

Le altre sette le farei comunque.
