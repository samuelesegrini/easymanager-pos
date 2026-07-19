# easymanager — Design v1

Data: 2026-07-19 · Stato: approvato a sezioni in sessione di brainstorming, in attesa di review finale sul documento.

## 1. Scopo e contesto

App iOS-only (iPhone + iPad) per la gestione operativa di **un singolo ristorante** grande, multi-reparto (cucina, pizzeria, bar, pasticceria) con sala ampia + dehors e più dispositivi contemporanei. Strumento interno: nessuna ambizione commerciale, quindi **niente multi-tenancy, licensing, onboarding self-service, CRM/loyalty, multi-sede, AI**.

La release iniziale è **big bang**: comande + sala, kitchen display, cassa fiscale, pagamenti POS e inventario insieme. Delivery (Glovo/Deliveroo) e prenotazioni (Google/TheFork/TripAdvisor) sono future ma l'architettura le predispone (§9).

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

## 2. Stack e vincoli

- SwiftUI, Swift 6 (strict concurrency), **iOS 17+** (gli iPad di sala non sono sempre gli ultimi).
- Un solo target app universale iPhone/iPad; distribuzione TestFlight/Ad Hoc (niente App Store pubblico).
- Unica dipendenza esterna di base: `supabase-swift`. Nessun SDK hardware: i protocolli Epson sono HTTP+XML puri.

## 3. Architettura runtime

```
                ┌─────────────── Supabase (cloud) ───────────────┐
                │  Postgres (verità: menù, ordini, tavoli,       │
                │  giacenze, postazioni)  ·  Auth  ·  Realtime   │
                │  Edge Functions (futuro: webhook delivery)     │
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
| `EMIntegrationsKit` | Protocolli `DeliveryProvider` / `BookingProvider` (futuro) | EMCore |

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
- `rooms`, `tables` — sale e dehors; tavolo: forma, posizione, coperti.
- `orders`, `order_lines` — ordine (tavolo, coperti, cameriere, stato, canale `sala|asporto|delivery` — il canale predispone il delivery futuro, §9); riga: piatto, qty, varianti, nota, **numero portata**, reparto, stato `inviata → in preparazione → pronta → servita`.
- `payments` — metodo, importo, riferimento transazione POS, numero documento fiscale.
- `products`, `stock_movements` — anagrafica con barcode; movimenti con **lotto e scadenza**. Giacenze e alert scadenza sono query, non tabelle.

### I quattro flussi vitali

1. **Comanda**: cameriere apre tavolo → compone (categoria → piatto → varianti → portata) → invia. Insert su Postgres → Realtime ai monitor del reparto → *il device del cameriere* stampa la comanda cartacea sulla stampante di reparto via LAN (routing riga→stampante in `stations`). Monitor e carta insieme: la carta è la rete di sicurezza.
   <!-- ponytail: stampa dal device mittente; se il Wi-Fi di sala si rivela inaffidabile, spooler sulla postazione cassa -->
2. **Pronto**: cuoco tocca la riga → `pronta` → Realtime → badge "ritira al pass" sul device del cameriere. "Esaurito" fa la strada inversa e disabilita il piatto in comanda ovunque.
3. **Conto**: cassa apre il tavolo → conto intero / alla romana / split per riga → sconti (con permesso) → importo al POS via `PaymentTerminal` → esito → `FiscalRegister` batte lo scontrino sulla RT → tavolo libero. Contanti: stesso flusso senza POS.
4. **Magazzino**: scan barcode (camera) → trova/crea prodotto → carico con quantità e scadenza. Vista scadenze ordinata + alert su ciò che scade entro N giorni. **Scarico v1 manuale** (distinta base / scarico per ricetta = v2).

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
- **Checkout**: split per riga / alla romana / per importo; sconti dietro permesso; preconto; **l'importo passa al POS senza ridigitarlo** (la fonte n.1 di errori di chiusura); esito nel documento fiscale con metodo corretto.
- **InventoryManager**: scan-first (camera come bottone principale), carico in due tap (qty + scadenza), scadenze a semaforo, soglie minime con **lista della spesa generata automaticamente** (pattern Comanda Assistant), esaurito ↔ menù sync.
- **Admin**: editor menù, editor mappa, staff/PIN, hardware con stampa di prova, vendite giorno/periodo.

## 9. Delivery e booking (futuro, predisposto)

Insight chiave dalla ricerca: **nemmeno iPratico integra Glovo/Deliveroo direttamente** — usa l'hub **Deliverect**, che espone un'unica API bidirezionale verso tutti i marketplace. Quindi:

- `EMIntegrationsKit` definisce ora solo `DeliveryProvider` e `BookingProvider` + le tabelle (`reservations`; gli ordini delivery sono `orders` con canale).
- Quando servirà: **un solo driver Deliverect** porta Glovo + Deliveroo + JustEat insieme; webhook → Edge Function Supabase → insert in Postgres → il KDS li vede col badge "Delivery" e la coda programmata, senza modifiche.
- Prenotazioni: stessa meccanica (TheFork / Google / SevenRooms → `reservations` → agenda con anti-sovrapposizione).
- Zero codice ora oltre a protocolli e tabelle.

## 10. Gestione errori (le tre classi che contano)

- **Internet giù**: coda FIFO con retry, UI "offline — N comande in attesa"; le stampe LAN continuano.
- **Stampante/RT**: errore esposto subito (carta finita, RT spenta) con "ristampa"; mai fallire in silenzio su comanda o scontrino.
- **POS**: timeout/rifiuto → ritenta, cambia metodo, o incasso manuale con motivazione. Il servizio non si blocca mai per un terminale.

## 11. Testing

- Unit test per package (Swift Testing): logica dominio, split conto, routing comande.
- Driver Epson contro un finto server HTTP locale che risponde come una TM/FP: l'XML si verifica senza hardware.
- Flussi vitali (comanda→KDS→pronto; conto→POS→scontrino) come test di integrazione su Supabase locale (`supabase start`).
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
- **Rimandiamo con cognizione**: delivery via Deliverect (un driver, tutti i marketplace); agenda prenotazioni con anti-sovrapposizione; scarico per ricetta (v2); pay-at-table QR e self-ordering (fuori scope per ora).
