# easymanager — Roadmap dei piani di implementazione

Spec di riferimento: `docs/superpowers/specs/2026-07-19-easymanager-design.md` (tutto in v1).
Ogni piano produce software funzionante e testabile da solo; si scrive in dettaglio solo quando il precedente è eseguito.

| # | Piano | Consegna verificabile | Spec |
|---|-------|----------------------|------|
| 1 | **Fondamenta** (questo: `2026-07-19-easymanager-plan-1-fondamenta.md`) | Monorepo + Supabase con schema core, EMCore (modelli, repository, coda offline, realtime, PIN), app shell che si configura come postazione e mostra la faccia del ruolo | §2 §3 §4 §6 |
| 2 | Hardware | `EMHardwareKit` (protocolli+registry) + `EMEpsonEPOS` (ePOS XML + Fiscal ePOS) testati contro mock HTTP; pannello admin hardware con stampa di prova | §7 |
| 3 | Sala e comande | `FloorPlanManager` (editor mappa, stati tavolo) + `OrderTaking` (flusso comanda, varianti, portate) + routing stampa per reparto; tabelle `rooms`, `tables`, `orders`, `order_lines` | §5 flussi 1-2, §8 |
| 4 | Kitchen Display | `KitchenDisplay`: vista ticket + vista aggregata, escalation cromatica, barra overview, richiami portata, coda programmata | §8 |
| 5 | Cassa | `Checkout`: split per consumazione/romana/importo, pagamenti multipli e misti, driver "POS manuale", scontrino via `FiscalRegister`; tabella `payments` | §5 flusso 3, §8 |
| 6 | Magazzino | `InventoryManager`: scan-first, carichi con lotto/scadenza, `recipe_items` + trigger scarico automatico, lista spesa, alert scadenze | §5 flusso 4, §8 |
| 7 | Prenotazioni + Loyalty | `Reservations` (agenda, anti-sovrapposizione, badge mappa) + `Loyalty` (`customers`, tessere QR, punti, riscatto) | §5 flusso 5, §8 |
| 8 | Integrazioni esterne | `EMIntegrationsKit` + `EMDeliverect` + `EMTheFork`/`EMGoogleReserve` + Edge Functions webhook (test con payload finti); attivazione reale dipende dai contratti partner | §9 |

## Piani 9-11 — dalla ricerca funzionale su iPratico (2026-07-31)

I piani 1-8 chiudono la spec. Questi tre chiudono la distanza da un gestionale
che il locale sa usare da solo. Nascono da tre documenti in `docs/analisi/`:
`2026-07-30-analisi-ipratico-eat.md` (lettura degli screenshot),
`2026-07-30-ipratico-vs-easymanager.md` (confronto per dimensione, §A-§H) e
`2026-07-31-ipratico-ricerca-funzionale.md` (funzioni emerse dal knowledge base
di iPratico, §1.1-1.9).

| # | Piano | Consegna verificabile | Origine |
|---|-------|----------------------|---------|
| 9 | **Autonomia del locale** (`2026-07-31-easymanager-plan-9-autonomia-locale.md`) | Info.plist con rete locale (la stampa LAN funziona su dispositivo) + endpoint Supabase compilato nel bundle (TestFlight non punta a localhost) + editor menù completo (prezzi, varianti, allergeni tipizzati, esaurito di giornata) + override di riga con permesso + coperto per sala | confronto §2.1-2.2 e §D; ricerca §1.5-1.6 |
| 10 | **Cassa commerciale** (`2026-08-03-easymanager-plan-10-cassa-commerciale.md`) | Conto sospeso con addebito al cliente + listini multipli (pranzo/cena/delivery) + registro documenti fiscali con esito Agenzia delle Entrate + reso merce + scontrino parcheggiato + buoni pasto + menù composti | ricerca §1.1, §1.2, §1.3, §1.4, §1.7 |
| 11 | Fondamenta UI | `EMStatus` (vocabolario unico degli stati, stesso colore e stessa icona in mappa/KDS/conti/agenda) + token colore e tipografia con varianti chiaro/scuro/alto contrasto + tap target ≥ 56pt ovunque + feedback aptico sulle azioni irreversibili + VoiceOver sulle schermate operative | confronto §E |

**Dipendenze:** 10 e 11 sono indipendenti tra loro; entrambi assumono fatto il 9
(il 10 perché i listini estendono le stesse tabelle che il 9 apre in scrittura,
l'11 perché tocca le view che il 9 aggiunge). Si scrivono in dettaglio quando il
precedente è eseguito.

**Le tre domande al titolare, risposte il 2026-08-03** (erano da porre prima del
Piano 10; ogni "sì" ha aggiunto un task, il "no" ha tolto quel lavoro dallo scope
per sempre):

1. **Menù composti — sì, tutti i tipi.** «In base al tipo di locale si può
   scegliere, il mio applicativo deve supportare tutti i tipi di menù»: gruppi di
   scelta con cardinalità `min`/`max` come dato, che coprono sia il menù fisso
   sia la composizione guidata. Piano 10, Task 12-14.
2. **Buoni pasto — sì.** Metodo di pagamento proprio, con la regola del non-resto.
   Piano 10, Task 11.
3. **Fattura e split payment PA — no.** Solo scontrino e reso: `fiscal_documents.kind`
   nasce senza `'fattura'`. Fuori scope finché il titolare non cambia idea.

Trasversale, in ogni piano: test per package (Swift Testing), integrazione su Supabase locale, commit frequenti (§11).
