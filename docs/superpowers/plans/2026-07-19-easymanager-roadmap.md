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

Trasversale, in ogni piano: test per package (Swift Testing), integrazione su Supabase locale, commit frequenti (§11).
