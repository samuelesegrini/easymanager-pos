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
| 12 | Chiusura giornaliera e registratori di ogni marca | Chiusura Z e rapporto X dall'app, con la chiusura registrata e ritrovabile + il dialetto fiscale che diventa **un profilo di dispositivo** invece di costanti Swift + un secondo driver non-Epson che dimostri che l'astrazione regge | emerso eseguendo il Piano 10 |

**Dipendenze:** 10 e 11 sono indipendenti tra loro; entrambi assumono fatto il 9
(il 10 perché i listini estendono le stesse tabelle che il 9 apre in scrittura,
l'11 perché tocca le view che il 9 aggiunge). Si scrivono in dettaglio quando il
precedente è eseguito.

## Piani 13-17 — dall'audit del 6 agosto 2026

Nascono da `docs/analisi/2026-08-06-audit-admin.md`, che guarda il progetto con
gli occhi di chi **amministra** il locale invece di chi ci lavora dentro. La
diagnosi in una riga: l'app sa far lavorare il locale, non sa farlo
amministrare.

| # | Piano | Consegna verificabile | Stato |
|---|-------|----------------------|-------|
| 13 | **Il magazzino che dice la verità** (`2026-08-07-piano-13-magazzino-design.md`) | Editor ricette (il motore del Piano 6 finalmente acceso) + costo sui movimenti + residuo FIFO che sistema scadenze e valore + food cost che non finge + la cucina registra lo spreco + `@AliquotaIVA` | **fatto** |
| 14 | Il locale si configura da solo | CRUD personale con `set_pin` e permessi, dispositivi, postazioni, editor mappa sala/tavoli, regole punti, `deleteCategory` | **fatto** (anagrafiche l'8 agosto; la pianta trascinabile il 16 dicembre) |
| 15 | I numeri del titolare | Viste + `report_day` con soli aggregati, `ReportView` con Swift Charts al posto di `IncassoView`, venduto vs incassato separati, aggregati per metodo (buoni pasto), export CSV | **fatto** (database il 9 agosto, `00030`; schermata, resa per cameriere, confronto settimanale, periodo e CSV il 16 dicembre, `00035`) |
| 16 | Identità, permessi e registro delle azioni | `staff_sessions` + `has_permission`, le RPC sensibili derivano l'identità server-side, `cancel_order` che sa chi, registro delle azioni sensibili | **fatto** il 16 dicembre (`00036`: il PIN apre il turno, otto RPC passano da un involucro che controlla il permesso, `action_log` immutabile, sezione Registro per l'admin). `submit_order` resta sull'identità dichiarata: una comanda può arrivare dalla coda dopo il cambio turno |
| 17 | Le rifiniture che sbloccano il venduto | Canale asporto in `open_order`, capienza prenotazioni + legame cliente, mappatura menù esterno + retry, topic realtime univoco, `unique` su `price_list_items` | **fatto** il 16 dicembre (`00037`: asporto al banco con listino e coperto del canale, capienza con limite di coperti sovrapposti, prenotazione legata al cliente dal telefono, piatti dei portali da mappare e riprova degli eventi falliti). Topic realtime univoco già fatto prima; `price_list_items` aveva già la chiave primaria che serviva |
| 18 | Il servizio senza intoppi (0.4) | Storno di una riga, tavoli spostati e uniti, conto diviso per piatti, postazione che regge senza rete | **scritto** il 22 dicembre (`00038`: lo stato di un conto lo cambiano solo le RPC; `00039`: `void_order_line` e `move_order`; copia locale di postazione, menù, tavoli e personale, PIN valido senza rete per 16 ore, comande in coda stampate al ritorno della rete). Incassi, storni e spostamenti restano solo in rete. Da provare su iPad veri staccando il Wi-Fi |

Fatta prima di tutti, da sola: la **migrazione 00025**, i tre timestamp su
`order_lines`. Un tempo non registrato oggi non si recupera domani, e il Piano
15 lo troverà già accumulato.

**Dipendenze:** solo 14 → 16. I permessi vanno prima assegnabili, poi resi
vincolanti.

### Piano 12 — quello che il Piano 10 ha scoperto e non ha chiuso

> **Stato (2026-12-16):** fatto sul branch `piano-12-chiusura-fiscale`. L'app ha
> la schermata *Documenti ▸ Chiusura giornata* (rapporto X e chiusura Z con
> conferma); il dialetto è un `FiscalDeviceProfile`; il secondo driver è
> `EMRCHPrintF`. Resta da provare su RT vere: rapporto X Epson
> (`printXReport`), e l'intero driver RCH.

Rimandato per scelta (2026-08-05): si fa insieme al supporto multi-marca, perché
farlo due volte — prima solo per Epson, poi di nuovo per gli altri — sarebbe
lavoro buttato.

**Cosa manca davvero, con i fatti a supporto:**

1. **La chiusura giornaliera non esiste nell'app.** `FiscalRegister.dailyClose()`
   e `FiscalXML.zReport()` ci sono dal Piano 2, ma nessuna schermata li chiama:
   verificato il 2026-08-05 con una ricerca su tutto `App/`. Oggi la giornata la
   si chiude dal pannello della stampante. È un obbligo di legge, ed è **il
   momento in cui i corrispettivi vengono trasmessi all'AdE** — quindi il
   registro dei documenti e il pulsante «Verifica invio» del Piano 10 controllano
   l'esito di una trasmissione che l'app non sa provocare. Serve anche il
   **rapporto X**, la lettura intermedia del cambio turno (c'era nel progetto
   `easymanager` del 2023 e funzionava).
2. **Il dialetto fiscale è cablato in Swift.** `FiscalXML.paymentCode`,
   `fiscalDepartment(forVat:)` e i `printRecMessage` di reso e saldo sono
   costanti con un commento `ponytail:` che dice «se la RT del locale li ha
   altrove, si cambia QUI». Va bene per una FP-81; non regge per una marca
   diversa, dove cambiano comandi, codici e perfino il trasporto. Il modo elegante
   è farne **un profilo di dispositivo** — codici pagamento, reparti IVA, formato
   dei richiami — così una marca nuova è configurazione più un trasporto sottile,
   non un pacchetto scritto da capo. È la stessa scelta già presa altrove nel
   progetto: le regole di dominio come dato, non cablate.
3. **La prova che l'astrazione regge** è un secondo driver non-Epson. Finché ce
   n'è uno solo, `FiscalRegister` è un'astrazione dichiarata e non verificata.

**Da portarsi dietro:** i valori confermati il 2026-08-05 (tipi pagamento `0`
contanti, `2` elettronico, `3` ticket, `5` non riscosso; l'`index` è taratura del
dispositivo) e la schermata **Hardware ▸ Diagnostica RT**, che è già il posto
giusto dove far vedere cosa si manda e cosa risponde.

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
