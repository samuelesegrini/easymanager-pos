# EMCheckout Redesign Implementation Plan

**Goal:** Resolve all eight tickets of the EMCheckout redesign while keeping
`swift test --enable-all-traits` green at every ticket boundary.

**Architecture:** One derivation of `CheckoutBlocker` with capability, readiness,
recommendation and repair as projections; one stored `CheckoutState` with every
projection derived; one internal runner owning the money lock and the operation
ritual; a store seam in the cassa's vocabulary with declared capabilities; fiscal
emission as a module reachable by saldo, sospensione and reso; deterministic
adapters as a shipped product.

**Spec:** `docs/superpowers/specs/2026-08-22-emcheckout-redesign.md`

## Global constraints

- Fiscal meaning does not change: the documento commerciale, the non riscosso,
  the saldo that richiama the original, the mancia outside the imponibile, and
  the sconto ripartito fra i reparti keep their present behaviour exactly.
- No automatic monetary, fiscal or destructive repair. `isSafeToAutoAttempt`
  keeps its present meaning.
- The 140 present tests are the floor. Monetary, concurrency, fiscal, mutation
  and riconciliazione tests are preserved, not rewritten to fit new structure.
- ADR-0001 is not reopened; persistence decisions stay in EMCore.
- Pre-1.0: interface breaks are intentional, no deprecated parallel paths.
- The DocC coverage test keeps covering every public symbol.

## Order of work

`T7` first (pure deletion — it shrinks what every later ticket must carry), then
the spec's graph:

```text
T7 orphans ── T1 blockers ── T2 state ── T3 runner ──┬── T5 seam ──┬── T4 fiscal
                                                     │             └── T6 testing
                                                     └── T8 intents
```

---

### T7 — Remove the orphaned operator surface

**Files:** `CheckoutModel.swift`, `CheckoutModelCashierCommands.swift`,
`CheckoutCashierTools.swift`, `CheckoutOperatorToolsSection.swift`,
`CheckoutFlowState.swift`, `CheckoutModelEvents.swift`,
`CheckoutModelProjections.swift`, `CheckoutScreenState.swift`,
`CheckoutView.swift`, `CheckoutConfiguration.swift`, the DocC landing page.

- [ ] Delete `offlineCommands`, `sessionLockStatus`, `operatorNotes` and their
      commands, events, failure case, sections and configuration flag.
- [ ] Delete `addOperatorNote` and `clearOfflineCommands` from `CheckoutActions`.
- [ ] Run `swift test --enable-all-traits`; remove the tests that only covered
      deleted structure, keep any that assert behaviour that survives.
- [ ] Commit: `refactor(checkout)!: togli la superficie operatore orfana`

**Why:** `CheckoutOfflineCommand` promises durability it does not have — no
database counterpart, no replay, hidden by default. The deletion test shows
nothing concentrates elsewhere. Recorded here so it can be re-introduced
deliberately as a durable outbox with the guarantees EMOrderTaking's delivery
module is given.

### T1 — One blocker table, four views

**Files:** new `CheckoutBlockers.swift`; `CheckoutCapabilities.swift`,
`CheckoutReadiness.swift`, `CheckoutActionRecommendation.swift`,
`CheckoutRepairSuggestion.swift`; new
`Tests/EMCheckoutTests/BlockerTableTests.swift`.

**Interfaces:**
- `CheckoutIntent`: the vocabulary of what the cassa is about to do.
- `CheckoutBlockerContext`: the seven facts, as one value instead of seven
  parameters threaded through five free functions.
- `checkoutBlockers(for:in:) -> [CheckoutBlocker]`: the one derivation.

- [ ] Write the table test first: for each intent, the blockers it reports.
- [ ] Implement `checkoutBlockers(for:in:)` by merging the six present
      derivations. Where they disagree the stricter rule wins, and each
      divergence gets a named regression test.
- [ ] Make `checkoutCapabilities`, `checkoutReadinessForSettlement`,
      `checkoutReadinessForSuspension` and `checkoutRecommendedAction`
      projections of the list.
- [ ] A blocker that survives an attempted operation maps to its
      `CheckoutFailure`: same fact, before and after.
- [ ] Commit: `refactor(checkout)!: una sola derivazione dei blocchi`

**Already done:** the capability/readiness divergence on `.invalidBill` was
fixed in `8ca8160` with four regression tests. Those tests become the floor this
ticket must keep passing.

### T2 — One loaded state

**Files:** new `CheckoutState.swift`; `CheckoutModel.swift`,
`CheckoutModelProjections.swift`, `CheckoutOperationalSnapshot.swift`,
`CheckoutScreenState.swift`, `CheckoutModelSession.swift`.

- [ ] Write the test: a model loaded from a store exposes one state value, and
      every projection is derived from it.
- [ ] Store one `CheckoutState`: the conto, the policy context, the last
      emission. `phase`, capabilities, readiness, recommendation and register
      summary become derived.
- [ ] Collapse `CheckoutOperationalSnapshot` and `CheckoutScreenState` — two
      aggregates that exist only to re-bundle what was scattered.
- [ ] Delete `updatePhase` and its sixteen call sites; `phase` is derived, so
      `recordTip` cannot forget it.
- [ ] Commit: `refactor(checkout)!: uno stato caricato, il resto derivato`

### T3 — The cassa operation runner

**Files:** new `CheckoutRunner.swift`; `CheckoutModelPayments.swift`,
`CheckoutModelAdjustments.swift`, `CheckoutModelFiscalEmission.swift`,
`CheckoutModelSession.swift`, `CheckoutModelEvents.swift`.

- [ ] Write the test: an operation whose effect throws still releases the lock,
      publishes its events and maps its failure — and the concurrency
      regressions (two incassi, POS in lettura, doppio saldo) keep passing.
- [ ] An internal runner takes the exclusive lock, evaluates the blockers, runs
      the effect, rereads the session, recomputes the fase, publishes the events
      and maps the failure. Every operation supplies only its effect.
- [ ] `attachCard` gains the lock it lacked; `recordTip` gains the
      riconciliazione guard it skipped.
- [ ] Commit: `refactor(checkout)!: un runner per il rituale delle operazioni`

### T5 — A seam shaped by the cassa

**Files:** `CheckoutDataStores.swift`; EMCore `Domain/Orders/OrderModels.swift`
and `Domain/Checkout/FiscalDocumentModels.swift` (public memberwise inits).

- [ ] EMCheckout owns its intake values and asks in its own vocabulary; the
      7-parameter `recordPayment` and 9-parameter `recordFiscalDocument` in
      EMCore's column order become cassa-shaped values.
- [ ] Capabilities become a declared value on the store instead of an `as?`
      cast at run time: an adapter can say what it supports.
- [ ] EMCore's public domain values gain public memberwise initialisers, so a
      test adapter no longer hand-writes JSON.
- [ ] Commit: `refactor(checkout)!: una seam con il vocabolario della cassa`

### T6 — `EMCheckoutTesting`

**Files:** `Package.swift`; new `Sources/EMCheckoutTesting/`;
`CheckoutPreviewSupport.swift`, `MockHardware.swift`, the four hand-rolled test
adapters and `TestJSON.swift`.

- [ ] A second library product carrying one in-memory adapter, the fixtures and
      the deterministic devices.
- [ ] Remove the `MockHardware` and `PreviewSupport` traits and their `#if`
      blocks from the shipping target. `FiscalDiagnostics` is a separate
      question and stays.
- [ ] Commit: `build(checkout)!: i doppi deterministici diventano un prodotto`

### T4 — Fiscal emission as a module

**Files:** new `CheckoutFiscalEmitter.swift`;
`CheckoutModelFiscalEmission.swift`, `App/Sections/ResoView.swift`.

- [ ] Lift emit → stamp → record → classify into its own module with the RT and
      the registry as its dependencies.
- [ ] `settle()`, `suspend()` and a new `refund()` all go through it.
- [ ] `ResoView` becomes a view again: it stops mapping `TransmissionStatus`
      itself, stops showing `String(describing: error)` after the RT has already
      printed, and gains riconciliazione.
- [ ] Commit: `refactor(checkout)!: l'emissione fiscale diventa un modulo`

### T8 — Intents instead of a closure matrix

**Files:** `CheckoutScreenState.swift`, `CheckoutView.swift` and its sections.

- [ ] `CheckoutActions` folds into one intent-taking closure over the runner.
- [ ] `CheckoutOperation` gains its parameters and becomes the command
      vocabulary it already half is.
- [ ] Commit: `refactor(checkout)!: le azioni diventano intenti`

### T9 — Integrated verification

- [ ] `swift test --enable-all-traits`, every other package suite, the app gate
      serially, `scripts/docs.sh` without warnings.
- [ ] Boundary checks: no trait `#if` in the shipping target except
      `FiscalDiagnostics`; no `as?` capability discovery; no `updatePhase`.
- [ ] Two-axis review from the fixed point at the start of this plan.
- [ ] Commit review fixes.
