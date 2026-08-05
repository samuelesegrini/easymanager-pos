# easymanager — Design v1

Data: 2026-07-19 · Stato: approvato a sezioni in sessione di brainstorming, in attesa di review finale sul documento.

## 1. Scopo e contesto

App iOS-only (iPhone + iPad) per la gestione operativa di **un singolo ristorante** grande, multi-reparto (cucina, pizzeria, bar, pasticceria) con sala ampia + dehors e più dispositivi contemporanei. Strumento interno: nessuna ambizione commerciale, quindi **niente multi-tenancy, licensing, onboarding self-service, multi-sede, AI**.

La release è **big bang e unica: non esiste una v2** — tutto entra nella v1: comande + sala, kitchen display, cassa fiscale, pagamenti POS (metodi multipli e misti), **prenotazione tavoli nativa + portali esterni** (Google/TheFork/TripAdvisor), **loyalty (tessere, punti, sconti)**, inventario con **scarico automatico per ricetta** e **delivery via hub Deliverect** (Glovo/Deliveroo/JustEat) (§9). Unico vincolo esterno: i driver delivery/booking richiedono contratti e credenziali API dei partner (account Deliverect, partnership TheFork — che copre anche TripAdvisor, Reserve with Google); il codice si scrive in v1, l'attivazione dipende da quei contratti.

Requisito trasversale: **hardware multi-marca** — stampanti, casse fiscali e POS di marche diverse devono essere aggiungibili/rimovibili facilmente. Epson è il primo driver concreto.

### Log delle decisioni

| Decisione | Scelta |
|---|---|
| Destino del prodotto | Solo un ristorante (no prodotto commerciale) |
| Tipo di locale | Grande, multi-reparto, sala + dehors |
| Hardware | Astrazione multi-marca; Epson primo driver |
| Verità dei dati | Cloud centrale (no hub locale) |
| Stack cloud | Supabase (Postgres + Auth + Realtime + Edge Functions) |
| Prima release | Big bang (comande + cassa + POS + inventario) |
| Account | Ruolo per dispositivo (postazione) + PIN personale |
| Struttura codice | Monorepo, Swift Package locali in `Packages/` |
| Versioning | Niente v2: tutte le funzionalità entrano nella v1 |
| Prenotazioni | Agenda nativa + portali esterni (TheFork/Google), tutto in v1 (§9) |
| Loyalty | Tessere con QR/codice cliente, punti per spesa, sconti a riscatto |
| Pagamenti | Metodi multipli e misti per conto; importo al POS sempre automatico |
| Split conto | Per consumazione (righe), alla romana, per importo |

## 2. Stack e vincoli

- SwiftUI, Swift 6 (strict concurrency), **iOS 27** — confermato dal titolare il 2026-08-05: gli iPad del locale sono tutti aggiornati. La riga diceva «iOS 17+ (gli iPad di sala non sono sempre gli ultimi)», ma il progetto è compilato per 27 fin dal Piano 1 e il codice usa API che sotto non esistono (`TabView(.sidebarAdaptable)`, Liquid Glass, `#Playground`): la spec era rimasta indietro, non il progetto. Il Piano 9 aveva segnalato la contraddizione senza risolverla. Se un domani servisse scendere, non è una riga di `project.yml`: è un lavoro su shell, sala, cassa e design system.
- Un solo target app universale iPhone/iPad; distribuzione TestFlight/Ad Hoc (niente App Store pubblico).
- Unica dipendenza esterna di base: `supabase-swift`. Nessun SDK hardware: i protocolli Epson sono HTTP+XML puri.

## 3. Architettura runtime

```
                ┌─────────────── Supabase (cloud) ───────────────┐
                │  Postgres (verità: menù, ordini, tavoli,       │
                │  giacenze, postazioni)  ·  Auth  ·  Realtime   │
                │  Edge Functions (webhook delivery e booking)   │
                └───────▲──────────▲──────────▲──────────▲───────┘
                        │          │          │          │
                 ┌──────┴───┐ ┌────┴────┐ ┌───┴─────┐ ┌──┴──────┐
                 │ iPad     │ │ iPhone  │ │ iPad    │ │ iPad    │
                 │ CASSA    │ │ SALA ×N │ │ CUCINA×4│ │ ADMIN   │
                 └────┬─────┘ └─────────┘ └─────────┘ └─────────┘
                      │ LAN (solo hardware)
          ┌───────────┼───────────────┐
    stampante RT   stampanti      POS bancario
    (Epson FP…)    comande (TM…)  (LAN/SDK)
```

- **Il cloud è la verità** per i dati; **l'hardware si parla solo in LAN** (stampe e pagamenti non passano mai dal cloud).
- La comanda arriva in cucina via **Supabase Realtime** (subscription sui cambi riga, filtrata per reparto): target < 1 s.
- Le **Edge Functions** ricevono i webhook di Deliverect e dei portali di prenotazione e inseriscono righe normali in Postgres (§9).
- **Mitigazione offline minima**: coda locale FIFO di scritture pendenti con retry; UI esplicita "offline — N comande in attesa". Le stampe LAN continuano a funzionare. Niente CRDT né merge: coda e basta.
  <!-- ponytail: coda FIFO senza riconciliazione; se l'offline diventa frequente valutare local-first vero -->

## 4. Package (monorepo `easymanager`, cartella `Packages/`)

| Package | Responsabilità | Dipende da |
|---|---|---|
| `EMCore` | Modelli dominio, client Supabase, repository, coda offline, auth PIN, ruoli | supabase-swift |
| `EMDesignSystem` | Tema, componenti condivisi (bottoni da sala, badge stato, tastierino PIN) | — |
| `EMHardwareKit` | **Solo protocolli**: `ReceiptPrinter`, `FiscalRegister`, `PaymentTerminal`, `BarcodeSource` + `HardwareRegistry` | — |
| `EMEpsonEPOS` | Driver Epson: ePOS-Print XML (TM) + Fiscal ePOS-Print (FP RT) | EMHardwareKit |
| `FloorPlanManager` | Mappa sala editabile, stati tavolo, unione/split | EMCore, EMDesignSystem |
| `OrderTaking` | Presa comanda: categorie, varianti, note, portate, invio per reparto | EMCore, EMDesignSystem |
| `KitchenDisplay` | View reparto: coda comande, stati, richiami portata | EMCore, EMDesignSystem |
| `Checkout` | Conto, split, sconti, POS, scontrino | EMCore, EMHardwareKit, EMDesignSystem |
| `InventoryManager` | Giacenze, carico via scan, scadenze con alert | EMCore, EMDesignSystem |
| `Reservations` | Agenda prenotazioni: slot, anti-sovrapposizione, legame tavoli | EMCore, EMDesignSystem |
| `Loyalty` | Clienti, tessere QR, punti, riscatto sconti | EMCore, EMDesignSystem |
| `EMIntegrationsKit` | Protocolli `DeliveryProvider` / `BookingProvider` | EMCore |
| `EMDeliverect` | Driver delivery via hub Deliverect (Glovo, Deliveroo, JustEat…) | EMIntegrationsKit |
| `EMTheFork`, `EMGoogleReserve` | Driver prenotazioni (TheFork copre anche TripAdvisor; Reserve with Google) | EMIntegrationsKit |

Regole:
- I feature package **non si importano tra loro**: comunicano solo attraverso i dati di `EMCore` (es. `Checkout` legge l'ordine dal repository, non conosce `OrderTaking`). L'app è l'unico compositore.
- Ogni package espone logica + views SwiftUI personalizzabili via theming/environment injection.
- Se un domani un package servirà altrove, si estrae in un repo suo; non si paga oggi il costo del multi-repo versionato.

L'app **EasyManager** mostra la faccia giusta (cassa / sala / cucina / admin) in base al ruolo della postazione — una sola app da mantenere, non quattro come iPratico.

## 5. Dati e flussi

### Schema Postgres (tabelle core)

- `stations` — postazioni: nome, ruolo (`cassa|sala|cucina|admin`), reparto assegnato, mappa stampanti.
- `staff` — persone: nome, hash PIN, permessi (cameriere, cassiere, cuoco, titolare).
- `menu_categories`, `menu_items` — nome, prezzo, IVA, **reparto di produzione**, varianti/aggiunte (jsonb), flag esaurito, allergeni.
- `recipe_items` — distinta base: menu_item → product con quantità; è la base dello scarico automatico del magazzino.
- `rooms`, `tables` — sale e dehors; tavolo: forma, posizione, coperti.
- `orders`, `order_lines` — ordine (tavolo, coperti, cameriere, stato, canale `sala|asporto|delivery` — il canale predispone il delivery futuro, §9); riga: piatto, qty, varianti, nota, **numero portata**, reparto, stato `inviata → in preparazione → pronta → servita`.
- `payments` — **N pagamenti per ordine** (split e misti): metodo (`contanti|pos|altro`), importo, riferimento transazione POS, numero documento fiscale, cliente loyalty (opzionale).
- `products`, `stock_movements` — anagrafica con barcode; movimenti con **lotto e scadenza**. Giacenze e alert scadenza sono query, non tabelle.
- `reservations` — nome, telefono, data/ora, coperti, tavolo assegnato (opzionale), stato `attesa|confermata|arrivata|no_show`, note. Vincolo anti-sovrapposizione per tavolo/orario.
- `customers` — anagrafica minima loyalty: nome, contatto, codice tessera (QR/barcode), saldo punti. I punti maturano sui `payments` (rate configurabile) e si riscattano come sconto.

### I quattro flussi vitali

1. **Comanda**: cameriere apre tavolo → compone (categoria → piatto → varianti → portata) → invia. Insert su Postgres → Realtime ai monitor del reparto → *il device del cameriere* stampa la comanda cartacea sulla stampante di reparto via LAN (routing riga→stampante in `stations`). Monitor e carta insieme: la carta è la rete di sicurezza.
   <!-- ponytail: stampa dal device mittente; se il Wi-Fi di sala si rivela inaffidabile, spooler sulla postazione cassa -->
2. **Pronto**: cuoco tocca la riga → `pronta` → Realtime → badge "ritira al pass" sul device del cameriere. "Esaurito" fa la strada inversa e disabilita il piatto in comanda ovunque.
3. **Conto**: cassa apre il tavolo → conto intero / alla romana / per importo / **per consumazione** (si spuntano le righe di chi paga; ogni parte può usare un metodo diverso, anche misto contanti+carta) → scan tessera loyalty (accredito punti, eventuale sconto a riscatto) → sconti (con permesso) → **ogni parte elettronica va al POS via `PaymentTerminal` senza ridigitare l'importo** → esito → `FiscalRegister` batte lo scontrino sulla RT → il tavolo si libera quando tutte le righe risultano pagate. Contanti: stesso flusso senza POS.
4. **Magazzino**: scan barcode (camera) → trova/crea prodotto → carico con quantità e scadenza. Vista scadenze ordinata + alert su ciò che scade entro N giorni. **Scarico automatico per ricetta**: ogni riga di comanda inviata scarica gli ingredienti secondo `recipe_items` (trigger Postgres, così vale per ogni canale: sala, asporto, delivery); lo scarico/carico manuale resta per rettifiche e sprechi. I piatti senza ricetta compilata semplicemente non scaricano nulla.
5. **Prenotazione**: telefonata o richiesta di persona → cassa/admin inserisce nome, telefono, data/ora, coperti, eventuale tavolo → l'agenda blocca le sovrapposizioni alla fonte → all'avvicinarsi dell'orario il tavolo appare "prenotato" sulla mappa di sala → all'arrivo un tap collega la prenotazione al tavolo e apre il servizio; i no-show restano tracciati.

## 6. Postazioni, ruoli, PIN

- Al primo avvio l'app si configura come **postazione** (ruolo + reparto + stampanti). Ogni postazione è un utente Supabase Auth creato dall'admin; RLS dà permessi grossolani per ruolo (una postazione cucina aggiorna solo stati riga, non tocca prezzi).
- Le **persone** si identificano con PIN veloce (tastierino) sopra la postazione: firma le azioni (`waiter_id`, chi ha scontato) e sblocca i permessi personali. Zero login lenti durante il servizio.
- Il titolare, da postazione admin, gestisce staff, menù, mappa, hardware.

## 7. Layer hardware

Protocolli in `EMHardwareKit`, volutamente piccoli:

```swift
protocol ReceiptPrinter  { func print(_ job: PrintJob) async throws }
protocol FiscalRegister  { func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome
                           func dailyClose() async throws }
protocol PaymentTerminal { func pay(_ amount: Money) async throws -> PaymentOutcome }
protocol BarcodeSource   { var codes: AsyncStream<Barcode> { get } }
```

- `HardwareRegistry`: istanze configurate per postazione (IP, modello, reparto), discovery Bonjour, health-check, stampa di prova dal pannello admin.
- **Aggiungere una marca = un package che implementa i protocolli + una voce nel registry.** Nessun'altra parte dell'app conosce la marca.
- **Driver Epson (`EMEpsonEPOS`)**, l'unico della v1:
  - comande/preconti: **ePOS-Print XML** — HTTP POST a `service.cgi` della stampante TM (URLSession + XML, zero SDK);
  - scontrino: **Fiscal ePOS-Print XML** verso la RT serie FP (FP-81 II RT / FP-90 III RT): voci, IVA, totale, metodo, chiusura giornaliera.
- **Barcode**: VisionKit `DataScannerViewController` (camera, nativo) come prima implementazione di `BarcodeSource`; un lettore bluetooth è solo un'altra implementazione.
- **POS bancario**: protocollo pronto; il primo driver concreto si scrive quando il terminale del locale è noto (strade tipiche in Italia: protocollo ECR su LAN Ingenico/Worldline, API SmartPOS Nexi, SDK SumUp). Fino ad allora: **"POS manuale"** (l'esito si digita) — il big bang non resta bloccato dal contratto bancario.

## 8. UI dei moduli (pattern derivati dall'analisi concorrenti, §12)

- **FloorPlanManager**: la mappa è la schermata di lavoro principale (pattern iPratico). Editor di sale/dehors, stato tavolo color-coded live, coperti visibili, one-tap apre la comanda, badge "piatto pronto al pass" sul tavolo. Unione/split tavoli.
- **OrderTaking**: categorie a sinistra, griglia piatti grande, varianti strutturate (niente note a voce), nota per riga, portate (1ª/2ª/dessert), multi-tavolo, esauriti disabilitati live, badge allergeni. Richiamo portata ("via i secondi del 12") come evento verso il KDS.
- **KitchenDisplay**: due viste switchabili — **a ticket** (colonne, stato per singola riga) e **aggregata per categoria** (il friggitore vede "8 fritture", pattern iPratico Cook "Fast Casual"). Filtro automatico per reparto dalla postazione. Escalation cromatica per attesa (verde→giallo→rosso, soglie configurabili), suono su nuova comanda, tap singolo per avanzare stato (pattern Comanda Assistant). Coda "ordini programmati" (pronta per il delivery futuro). **Barra di riepilogo d'insieme sempre visibile** (n. ticket, il più vecchio, per stato) — corregge la lamentela n.1 documentata sul KDS di Comanda Assistant.
- **Checkout**: split **per consumazione** (spunti le righe di chi paga), alla romana o per importo; ogni parte col suo metodo, anche misto; sconti dietro permesso; preconto; **l'importo passa al POS senza ridigitarlo** (la fonte n.1 di errori di chiusura); esito nel documento fiscale con metodo corretto; scan tessera loyalty dalla cassa (camera, riuso di `BarcodeSource`).
- **Reservations**: vista agenda per giorno (colonne orarie), inserimento rapido, conflitti bloccati alla fonte, badge "prenotato" sui tavoli in mappa all'avvicinarsi dell'orario, stati arrivata/no-show.
- **Loyalty**: alla cassa scan tessera o inserimento codice cliente → saldo punti visibile → riscatto sconto a un tap. In admin: anagrafica clienti, regole punti (1 punto ogni X €, soglie di riscatto), generazione tessere con QR stampabili (pattern iPratico: card PVC con QR variabile).
- **InventoryManager**: scan-first (camera come bottone principale), carico in due tap (qty + scadenza), scadenze a semaforo, soglie minime con **lista della spesa generata automaticamente** (pattern Comanda Assistant), esaurito ↔ menù sync.
- **Admin**: editor menù, editor mappa, staff/PIN, hardware con stampa di prova, vendite giorno/periodo.

## 9. Delivery e booking (in v1)

Insight chiave dalla ricerca: **nemmeno iPratico integra Glovo/Deliveroo direttamente** — usa l'hub **Deliverect**, che espone un'unica API bidirezionale verso tutti i marketplace. Quindi:

- `EMIntegrationsKit` definisce i protocolli `DeliveryProvider` e `BookingProvider`; i driver concreti sono package separati come per l'hardware (§4).
- **Delivery**: un solo driver `EMDeliverect` porta Glovo + Deliveroo + JustEat insieme; webhook → Edge Function Supabase → insert di `orders` con canale `delivery` → il KDS li vede col badge "Delivery" e nella coda programmata; accettazione/rifiuto e "pronto" tornano a Deliverect (flusso bidirezionale).
- **Prenotazioni**: stessa meccanica — `EMTheFork` (copre anche TripAdvisor, stesso gruppo) e `EMGoogleReserve` → webhook → tabella `reservations` → compaiono nell'agenda nativa del modulo `Reservations` accanto a quelle telefoniche.
- Vincolo esterno dichiarato in §1: servono contratti/credenziali dei partner; il codice è in v1, l'attivazione segue i contratti. Fino ad allora i moduli funzionano con i soli canali interni.

## 10. Gestione errori (le tre classi che contano)

- **Internet giù**: coda FIFO con retry, UI "offline — N comande in attesa"; le stampe LAN continuano.
- **Stampante/RT**: errore esposto subito (carta finita, RT spenta) con "ristampa"; mai fallire in silenzio su comanda o scontrino.
- **POS**: timeout/rifiuto → ritenta, cambia metodo, o incasso manuale con motivazione. Il servizio non si blocca mai per un terminale.

## 11. Testing

- Unit test per package (Swift Testing): logica dominio, split conto, routing comande.
- Driver Epson contro un finto server HTTP locale che risponde come una TM/FP: l'XML si verifica senza hardware.
- Flussi vitali (comanda→KDS→pronto; conto→POS→scontrino; scarico per ricetta) come test di integrazione su Supabase locale (`supabase start`).
- Edge Functions dei webhook testate con payload registrati/finti di Deliverect e dei portali booking (i contratti veri non servono per testare il parsing e l'insert).
- Pre go-live: checklist manuale su hardware vero in LAN.

## 12. Allegato — Sintesi analisi concorrenti (2026-07-19)

Fonti: siti ufficiali, App Store/Play Store, recensioni, docs, fonti terze. Digest grezzo completo: ~290 feature catalogate (agenti di ricerca, journal di workflow).

### iPratico (ipratico.com) — suite modulare Apple-centric, fascia alta

- Ecosistema di app separate: Eat (cassa iPad), Waiter (comande iPhone), Cook (KDS), Cloud (report), EatUp Online/In Store, Menu, Kiosk, Digital Tip, FitBiz, Click&Collect/PayST. Vendita consulenziale, nessun listino pubblico, kit hardware bundle (Minimal/Supreme).
- **Architettura offline-first** con sync (FAQ ufficiale) — l'opposto della nostra scelta cloud-central; per questo la nostra coda offline è irrinunciabile.
- Hardware citato con modelli precisi: fiscali RT **Epson FP81II RT** (+ customer display), RCH PRINT! RT (+ D220 LCD), Ditron RT; comande **Epson TM-P80II** (USB-C/Wi-Fi), portatile **TM-P20II**, RCH PRINT! WiFi, POS PRINTER 9000; casse automatiche Cashmatic Cash 2/4 tagli, Cashlogy; bilance Helmac; scanner indossabile ProGlove MARK 2; customer display = secondo iPad 10.2.
- KDS Cook: **3 viste** (Full Service a ticket con filtri; Fast Casual a liste aggregate per categoria; Quick Service a doppio elenco to-do/done), stato per singolo prodotto, priorità, planning ordini futuri, comandi vocali, multilingua.
- Pagamenti: importo dalla cassa al POS senza ridigitazione; provider Nexi, Worldline, Ingenico, PayPal, Satispay, Apple Pay, PostePay, Dojo, WinEPTS; Tap to Pay su iPhone; pay-at-table QR (Qodeup, TheFork PAY).
- Delivery: **via hub Deliverect** (Glovo/Deliveroo mai citati direttamente); canale proprietario EatUp Online a 0% commissioni con zone/tariffe/orari limite. Prenotazioni: agenda nativa 24/7 (sito/Google/landing, anti double-booking, promemoria) + TheFork, Plateform, SevenRooms.
- Magazzino: scarico ingredienti per ricetta (distinta base) nativo + Marketman/Tomato AI/ShoWine.
- Upselling in presa d'ordine, schede prodotto per cross-selling, monitoraggio staff, multi-sede, "Chiedi a Eat" (query AI in linguaggio naturale sui KPI).

### Comanda Assistant (comandaassistant.com/it) — mobile-first low-cost, sviluppatore singolo

- 3 app: Business (POS/gestionale), Kitchen (KDS gratuito), WaiSelf (self-ordering cliente). 100% cloud, zero server/PC, "meno di 500 € per partire". Freemium: Free 30 comande/giorno; Basic 19,99 €/mese; Premium 49,99 €/mese (statistiche, "ComandaAI", Fatture in Cloud, menù AR). Abbonamenti via store.
- KDS: escalation cromatica per tempo trascorso (soglie personalizzabili), timer verde su completate, suono, notifica push "pronto" ai camerieri, ristampa, filtri asporto/delivery, 1-8 colonne su iPad.
- Fiscale: **solo registratori esterni XON/XOFF** + fatturazione delegata a Fatture in Cloud — nessun RT integrato.
- Punti deboli documentati (recensioni/fonti terze): KDS **senza vista d'insieme** (si perde la posizione scorrendo — lamentela n.1); niente SumUp nonostante richieste; WaiSelf debole (3/5); Android tardivo; nessun backoffice web; compatibilità hardware opaca (nessuna lista modelli); bus factor 1.

### Cosa ne facciamo

- **Copiamo**: mappa sala come home operativa; flusso comanda guidato con varianti strutturate; KDS a doppia vista (ticket + aggregata) con escalation cromatica; importo cassa→POS senza ridigitazione; lista spesa automatica; scan-first per il magazzino; routing comande per reparto.
- **Correggiamo**: overview sempre visibile nel KDS (lamentela Comanda Assistant); una sola app invece di 3-4; parte fiscale integrata via RT Epson (gap di Comanda Assistant).
- **Tutto in v1** (decisione 2026-07-19: niente v2): delivery via Deliverect (un driver, tutti i marketplace), portali di prenotazione esterni, scarico per ricetta. Restano fuori solo pay-at-table QR e self-ordering del cliente: mai richiesti — si aggiungono solo se il titolare li chiederà.
