# Integrazioni esterne (Piano 8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Far entrare nel locale gli ordini delivery (Glovo/Deliveroo/JustEat via l'hub **Deliverect**) e le prenotazioni dai portali (**TheFork**, che copre anche TripAdvisor, e **Reserve with Google**), come righe normali di `orders` e `reservations` — indistinguibili da quelle interne per cucina, cassa e agenda.

**Architecture:** I portali chiamano **Edge Functions** Supabase; le funzioni validano la firma, registrano l'evento grezzo e delegano a una RPC che scrive nel dominio. Nessun driver esterno parla mai direttamente con le tabelle. L'app resta spettatrice: il KDS vede gli ordini delivery perché sono ordini, l'agenda vede le prenotazioni esterne perché sono prenotazioni. `EMIntegrationsKit` definisce solo i protocolli (come `EMHardwareKit` per l'hardware); `EMDeliverect`, `EMTheFork`, `EMGoogleReserve` sono driver sostituibili. **Il codice entra in v1, l'attivazione dipende dai contratti partner** (spec §1, §9): tutto si prova con payload finti, senza credenziali vere.

**Tech Stack:** Swift 6 (package driver), Deno/TypeScript (Edge Functions Supabase), Postgres, Swift Testing, payload registrati come fixture JSON.

## Global Constraints

- **Package `[.iOS("27.0"), .macOS("27.0")]`, `defaultLocalization: "it"`, prefisso `EM`** — come tutti gli altri dopo il refactor di naming. `EMIntegrationsKit` non dipende da nulla se non `EMCore`; i driver dipendono solo da `EMIntegrationsKit`.
- **Un webhook non si fida mai**: firma verificata prima di qualunque scrittura, payload sconosciuto rifiutato con 4xx, nessun errore silenzioso. Un evento non firmato non tocca il database.
- **Idempotenza obbligatoria**: i portali riprovano. Ogni evento porta un identificativo esterno; ricevere due volte lo stesso non crea due ordini (stessa difesa di `submit_order` con `submission_id`, Piano 3).
- **Niente credenziali nel repo**: chiavi e segreti stanno nei secret dell'Edge Runtime (`supabase secrets`), mai in git, mai nei test. I test usano payload finti e segreti fittizi.
- **Lingua di dominio italiana** per il codice dell'app; i nomi dei campi dei partner restano quelli loro (sono contratti esterni).
- **Test**: unit sul parsing (payload → dominio) senza rete; harness DB per le RPC di import; Edge Functions provate con `supabase functions serve` e payload registrati. Nessun test richiede un contratto attivo.

---

### Task 1: Schema — import esterno idempotente per ordini e prenotazioni

**Files:**
- Create: `supabase/migrations/00011_integrations.sql`
- Create: `scripts/check_integrations_db.sh`
- Modify: `scripts/verify.sh`

**Interfaces:**
- Produces:
  - `webhook_events(id, source, external_id, kind, payload jsonb, received_at, processed_at, error)` — il diario grezzo di ciò che è arrivato: senza, un import sbagliato non è diagnosticabile. `unique (source, external_id)`.
  - `orders.external_ref text`, `orders.external_source text` + `unique (external_source, external_ref)` — l'ordine delivery ricorda da dove viene.
  - `reservations.external_ref text`, `reservations.external_source text` + unique analogo.
  - RPC `import_external_order(p_source text, p_external_ref text, p_channel text, p_covers int, p_customer_name text, p_lines jsonb) returns uuid`.
  - RPC `import_external_reservation(p_source text, p_external_ref text, p_name text, p_phone text, p_starts_at timestamptz, p_ends_at timestamptz, p_covers int, p_note text) returns uuid`.

> **Scoperta dalla recon, da non ignorare:** `submit_order` (Piano 3) esige `p_table_id` e chiama sempre `open_order`, quindi **non è riusabile per il delivery**, che un tavolo non ce l'ha (il vincolo `sala_needs_table` lo prevede già). Serve la RPC dedicata qui sopra, che inserisce l'ordine con `channel='delivery'` e `table_id null`, e le righe **riusando il trigger di snapshot** (`order_lines_snapshot_menu`) così prezzi, reparto e IVA restano congelati come per gli ordini interni — e lo scarico automatico di magazzino (Piano 6) scatta da sé.

- [ ] **Step 1: harness che fallisce** — `scripts/check_integrations_db.sh` deve verificare:
  - `webhook_events` esiste, `authenticated` **non** ci scrive (solo `service_role`, che è chi gira dentro l'Edge Function);
  - `import_external_order` crea un ordine `delivery` **senza tavolo**, con le righe valorizzate dal trigger (prezzo e reparto non nulli);
  - **rieseguirla con lo stesso `external_ref` non crea un secondo ordine** e ritorna lo stesso id;
  - le righe importate scaricano il magazzino se il piatto ha una ricetta (riuso del Piano 6);
  - `import_external_reservation` crea una prenotazione visibile in `reservations_day`, e il **vincolo anti-sovrapposizione continua a valere** anche per le prenotazioni esterne (due portali non possono prendere lo stesso tavolo: se `table_id` è nullo il vincolo non si applica, quindi l'import **non assegna il tavolo** — lo assegna la sala, e lì il vincolo scatta);
  - un ruolo di postazione (`cassa`) **non** può chiamare le RPC di import: sono di `service_role`.
- [ ] **Step 2: eseguilo, deve fallire** (`webhook_events` inesistente).
- [ ] **Step 3: scrivi la migrazione** con le colonne, gli unique, e le due RPC `security definer` che verificano `auth.role() = 'service_role'` invece di `station_role()` (chi chiama è la funzione, non una postazione). L'idempotenza si ottiene con `on conflict (external_source, external_ref) do nothing` + rilettura dell'id esistente, come `submit_order`.
- [ ] **Step 4:** `supabase migration up && ./scripts/check_integrations_db.sh` → `INTEGRATIONS DB OK`.
- [ ] **Step 5:** aggancia l'harness a `verify.sh`.
- [ ] **Step 6:** commit `feat(db): import esterno idempotente per ordini delivery e prenotazioni`.

---

### Task 2: `EMIntegrationsKit` — i protocolli, nient'altro

**Files:**
- Create: `Packages/EMIntegrationsKit/Package.swift` (dipende da `EMCore`)
- Create: `Packages/EMIntegrationsKit/Sources/EMIntegrationsKit/Providers.swift`
- Create: `Packages/EMIntegrationsKit/Sources/EMIntegrationsKit/ExternalModels.swift`
- Create: `Packages/EMIntegrationsKit/Tests/EMIntegrationsKitTests/ModelTests.swift`

**Interfaces:**
```swift
public struct ExternalOrder: Sendable, Equatable {   // ciò che un portale delivery consegna
    public let source: String, externalRef: String
    public let customerName: String?, covers: Int
    public let lines: [ExternalOrderLine]            // menuItemRef, quantity, note
    public let scheduledAt: Date?                    // ordine programmato
}
public struct ExternalReservation: Sendable, Equatable { … }
public enum ExternalOrderState: String, Sendable { case accepted, rejected, ready }

public protocol DeliveryProvider: Sendable {
    func parseOrder(_ payload: Data) throws -> ExternalOrder      // payload -> dominio
    func send(_ state: ExternalOrderState, for externalRef: String) async throws
}
public protocol BookingProvider: Sendable {
    func parseReservation(_ payload: Data) throws -> ExternalReservation
}
public enum IntegrationError: Error, Sendable, Equatable {
    case malformedPayload(String), unknownItem(String), notConfigured, rejected(String)
    public var displayMessage: String { … }          // come HardwareError: mai errori muti
}
```
- [ ] Test: i modelli sono `Equatable` e `IntegrationError.displayMessage` copre ogni caso. Nessun test di rete: qui non c'è rete.
- [ ] Commit `feat(integrations): EMIntegrationsKit — protocolli delivery e booking`.

---

### Task 3: `EMDeliverect` — parsing e stato, contro payload registrati

**Files:**
- Create: `Packages/EMDeliverect/…` (dipende da `EMIntegrationsKit`)
- Create: `Packages/EMDeliverect/Tests/EMDeliverectTests/Fixtures/*.json` — payload **finti** costruiti sulla forma documentata di Deliverect (ordine singolo, ordine programmato, ordine con note e varianti, payload malformato)
- Create: `Packages/EMDeliverect/Tests/EMDeliverectTests/ParsingTests.swift`

- [ ] **Step 1: test che fallisce** — `parseOrder` su ogni fixture: campi mappati correttamente; un payload malformato **solleva** `IntegrationError.malformedPayload` invece di restituire un ordine mezzo vuoto; un ordine programmato porta `scheduledAt`.
- [ ] **Step 2–3:** implementa il driver. `send(_:for:)` usa `URLSession` verso l'endpoint Deliverect: **testato contro un finto server HTTP locale**, come fece `EMEpsonEPOS` col `FakeEpsonServer` (Piano 2) — quel pattern esiste già, riusarlo.
- [ ] **Step 4:** commit `feat(deliverect): driver delivery — parsing payload e ritorno stato`.

> Nota di scoperta attesa: il legame fra il `menuItemRef` del portale e il `menu_items.id` locale non esiste ancora. Servirà una mappatura (`external_menu_map`) o una convenzione sul codice piatto. **Decidila nel Task 1 se emerge lì**, altrimenti aggiungi la tabella qui e annotalo nel report: è il punto in cui un'integrazione vera si rompe per primo.

---

### Task 4: Edge Function `delivery-webhook`

**Files:**
- Create: `supabase/functions/delivery-webhook/index.ts`
- Create: `supabase/functions/_shared/verify.ts` (verifica firma HMAC, condivisa)
- Create: `scripts/check_edge_functions.sh` (avvia `supabase functions serve`, spara i payload di fixture, verifica gli effetti)

- [ ] **Step 1:** harness che fallisce: POST firmato → 200 e ordine presente; POST **non firmato** → 401 e **nessuna riga scritta**; stesso evento due volte → un solo ordine.
- [ ] **Step 2–3:** implementa la funzione: verifica firma → `insert into webhook_events` → `rpc('import_external_order')` → risposta. Il segreto arriva da `Deno.env.get("DELIVERECT_WEBHOOK_SECRET")`, mai hardcoded. `verify_jwt = false` nella config (il chiamante è un partner, non un utente), **quindi la firma è l'unica difesa** — nessuna scorciatoia.
- [ ] **Step 4:** commit `feat(edge): webhook delivery con verifica firma e idempotenza`.

---

### Task 5: `EMTheFork` + `EMGoogleReserve` + Edge Function `booking-webhook`

**Files:**
- Create: `Packages/EMTheFork/…`, `Packages/EMGoogleReserve/…` (entrambi `BookingProvider`)
- Create: `supabase/functions/booking-webhook/index.ts`

- [ ] Stessa forma del Task 3–4: fixture per portale, parsing testato, funzione che verifica la firma e chiama `import_external_reservation`.
- [ ] **Il tavolo non si assegna dall'esterno**: la prenotazione importata arriva senza tavolo (`table_id null`), così il vincolo anti-sovrapposizione non può essere violato da un portale che non conosce la sala. Il tavolo lo mette la cassa dall'agenda, e lì il vincolo protegge (Piano 7).
- [ ] Commit `feat(booking): driver TheFork e Reserve with Google + webhook prenotazioni`.

---

### Task 6: App — badge Delivery e pannello integrazioni

**Files:**
- Modify: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenViews.swift` (badge canale)
- Modify: `Packages/EMReservations/Sources/EMReservations/AgendaView.swift` (origine prenotazione)
- Create: `App/Sections/IntegrazioniView.swift` (stato: ultimi eventi ricevuti, errori, ultima sincronizzazione)
- Modify: `App/Shell/RoleShellView.swift`, `project.yml`, cataloghi it/en

- [ ] Il KDS mostra già `channel`: aggiungi il badge «Delivery» visibile sul ticket (spec §8: gli ordini delivery si distinguono a colpo d'occhio) e la **coda programmata** per quelli con `scheduledAt` futuro.
- [ ] L'agenda mostra da quale portale arriva una prenotazione.
- [ ] `IntegrazioniView` (ruolo admin) legge `webhook_events`: cosa è arrivato, cosa ha fallito e perché. È la finestra su un sistema che per definizione riceve cose che non controlli.
- [ ] **Step finale:** `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK`; build app verde; prova manuale coi payload di fixture.
- [ ] Commit `feat(app): badge delivery nel KDS, origine in agenda, pannello integrazioni`.

---

## Completion checklist

- [ ] Ogni Task 1–6 ha commit e review task-scoped pulita.
- [ ] `EM_IT=1 ./scripts/verify.sh` → `VERIFY OK` (incl. `INTEGRATIONS DB OK` e l'harness Edge Functions).
- [ ] Un webhook **non firmato non scrive niente**; uno ripetuto non duplica.
- [ ] Un ordine delivery compare in cucina come gli altri e scarica il magazzino se il piatto ha una ricetta.
- [ ] Una prenotazione esterna compare in agenda **senza tavolo**; assegnarlo passa dal vincolo anti-sovrapposizione.
- [ ] Nessuna credenziale nel repo: i test girano con segreti finti.
- [ ] Aggiornare `.superpowers/sdd/progress.md`.

## Fuori scope (dichiarato)

- **Attivazione reale coi partner**: serve contratto Deliverect e partnership TheFork/Google (spec §1). Il codice è pronto e provato con payload finti; accendere l'integrazione è una configurazione, non uno sviluppo.
- **Menu push verso i portali** (pubblicare il listino su Glovo/Deliveroo): Deliverect lo supporta, ma è un flusso inverso con il suo ciclo di approvazioni. Si aggiunge quando il locale avrà un contratto attivo e un listino stabile.
- **Pay-at-table QR e self-ordering cliente**: mai richiesti (spec §12), restano fuori.
- **Riconciliazione contabile delle commissioni** dei marketplace: è lavoro da gestionale contabile, non da POS.
