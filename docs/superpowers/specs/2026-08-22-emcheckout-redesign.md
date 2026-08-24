# EMCheckout redesign

**Status:** approved on 2026-08-23. Implementation plan:
[`2026-08-23-emcheckout-redesign.md`](../plans/2026-08-23-emcheckout-redesign.md).

This specification applies the reasoning of
[`2026-08-22-emcore-0.1-architecture-design.md`](2026-08-22-emcore-0.1-architecture-design.md)
to `EMCheckout` itself. It does not re-open
[`ADR-0001`](../../adr/0001-keep-supabase-behind-emcore-seam.md): the vendor stays
behind EMCore's seam, and this work only narrows what crosses it.

The EMCore specification names EMCheckout the reference — *"EMCheckout already
demonstrated the intended seam"*. That is true of the seam's **direction**:
feature-owned, `Sendable`, one live adapter and one deterministic adapter. It is
not true of its **shape**, of the state behind it, or of the ritual every
operation performs before it moves money.

## Outcome

`CheckoutModel` stops being fifteen mutable properties guarded by discipline. One
`CheckoutState` value carries the loaded conto; one module derives the blocchi;
one runner owns the lock, the guards, the reread, the fase and the events; the
store seam speaks the cassa's vocabulary instead of the database's; fiscal
emission becomes a module the reso can also reach; the deterministic adapters
ship as a product instead of hiding behind SwiftPM traits.

## Evidence

Measured on the working tree of `refactor-pacchetti` at 2026-08-22, with
`swift test --enable-all-traits` green at 134 tests in 20 suites:

- 47 public types; `CheckoutModel` carries 15 public mutable properties across
  eight files.
- `CheckoutBlocker` is derived six times: `checkoutCapabilities`,
  `checkoutReadinessForSettlement`, `checkoutReadinessForSuspension`, and by hand
  inside `settle()`, `suspend()` and `applyDiscount()`. The derivations disagree —
  capabilities never report `.invalidBill`, settlement readiness never reports a
  disabled payment method.
- The same seven facts — `session, redeemablePoints, scenario, paymentPolicy,
  lastFiscalEmission, lastChangeDue, completionPreference` — are threaded by hand
  through five free functions.
- `phase` is stored **and** derived: seven call sites must remember
  `updatePhase(checkoutPhase(for: session, …))`. `recordTip` does not.
- The operation prologue is retyped per call site: `publish(.operationStarted)`
  ×14, `beginExclusiveOperation` ×8, the lock/riconciliazione guard ×8,
  `mapFailure`/`fail` ×14 — and four sites type it differently.
  `attachCard` takes no lock; `recordTip` skips the riconciliazione guard.
- Five data-store interfaces, 14 methods, with a 7-parameter `recordPayment` and
  a 9-parameter `recordFiscalDocument` in EMCore's column order.
- `Order` and `FiscalDocument` expose only `init(from decoder:)`, so four test
  adapters hand-write JSON and the test target carries `TestJSON.swift` to decode
  it.
- Two of the five interfaces are optional capabilities discovered by `as?` at
  run time: an adapter cannot declare what it supports.
- `App/Sections/ResoView.swift` re-implements emit-then-record in a SwiftUI view:
  it maps `TransmissionStatus` itself, never stamps the order, and on a registry
  failure shows `String(describing: error)` while the RT has already printed. No
  riconciliazione is produced.
- `offlineCommands`, `sessionLockStatus` and `operatorNotes` have zero callers
  outside the package, no database counterpart, no durability, and are hidden by
  default behind `showsOperatorDiagnostics`.
- `CheckoutActions` forwards 18 closures one-to-one — the shape the EMCore
  specification condemns in `SalaFlowModel.Dependencies`.
- EMHardwareKit and EMFiscalIT ship `…Testing` products. EMCheckout ships three
  traits and `#if` blocks inside the shipping target.

## Goals

1. One derivation of `CheckoutBlocker`, with capability, prontezza, azione
   consigliata and riparazione as views over it — the decision `CONTEXT.md`
   already records.
2. One stored state value; every projection derived from it.
3. One runner owning the money lock and the operation ritual.
4. A store seam shaped by the cassa, with declared capabilities.
5. Fiscal emission as a module, reachable by saldo, sospensione and reso.
6. Deterministic adapters as a product.
7. A public surface with no declaration that has no caller.

## Non-goals

- Re-opening ADR-0001, or moving persistence decisions into EMCheckout.
- A generic query, table or RPC interface.
- Changing what the RT prints, or any fiscal meaning: the documento
  commerciale, the non riscosso, the saldo that richiama the original, the
  mancia outside the imponibile, and the sconto ripartito fra i reparti all keep
  their present behaviour exactly.
- Automatic monetary, fiscal or destructive repair. `isSafeToAutoAttempt` keeps
  its present meaning.
- Retaining the pre-redesign public surface as deprecated parallel paths.

## Design principles

- **Depth:** a caller learns the intent, not the ritual.
- **Locality:** the money lock, the blocchi and the emission invariant each live
  in one module.
- **Leverage:** one derivation pays back across four views and every test.
- **The interface is the test surface:** the deterministic adapter is a shipped
  product, not a `#if`.
- **The deletion test:** anything whose removal concentrates nothing gets removed.

## Task graph

Tickets are a graph, not a sequence. `T1` and `T7` are the opening frontier.

```text
T1 blockers ──┬── T2 state ── T3 runner ──┬── T5 seam ──┬── T4 fiscal emission
              │                           │             └── T6 testing product
T7 operator ──┘                           └── T8 intents
```

### T1 — One blocker table, four views
**Blocked by:** nothing.
One module derives `[CheckoutBlocker]` for a given intent from the state.
`checkoutCapabilities`, `checkoutReadinessForSettlement`,
`checkoutReadinessForSuspension` and `checkoutRecommendedAction` become
projections of that list. A blocker that survives an attempted operation maps to
its `CheckoutFailure`, closing the loop `CONTEXT.md` describes: same fact, before
and after. Divergences found while merging the six derivations are resolved in
favour of the stricter rule and recorded as regression tests.

### T7 — Remove the orphaned operator surface
**Blocked by:** nothing.
Delete `offlineCommands`, `sessionLockStatus`, `operatorNotes` and their
commands, events, failure case and sections. `CheckoutOfflineCommand` promises
durability it does not have, and the deletion test shows nothing concentrates
elsewhere. Recorded here so it can be re-introduced deliberately as a durable
checkout outbox with the guarantees EMOrderTaking's delivery module is given.

### T2 — One loaded state
**Blocked by:** T1.
Store one `CheckoutState`: the conto, the policy context, the last emission.
`phase`, capabilities, readiness, recommendation and register summary become
derived. `CheckoutOperationalSnapshot` and `CheckoutScreenState` — two aggregates
that exist only to re-bundle what was scattered — collapse into it.

### T3 — The cassa operation runner
**Blocked by:** T1, T2.
An internal runner takes the exclusive lock, evaluates the blockers, runs the
effect, rereads the session, recomputes the fase, publishes the events and maps
the failure. Every operation supplies only its effect. The concurrency
regressions — two incassi, POS in lettura, doppio saldo — keep passing unchanged.

### T5 — A seam shaped by the cassa
**Blocked by:** T3.
EMCheckout owns its intake values and asks in its own vocabulary, with
capabilities as a declared value rather than an `as?` cast. EMCore's domain
modules translate at the confine, per `CONTEXT-MAP.md`. Requires EMCore's public
domain values to be constructible without a decoder.

### T4 — Fiscal emission as a module
**Blocked by:** T3, T5.
Lift emit → stamp → record → classify into its own module with the RT and the
registry as its dependencies. `settle()`, `suspend()` and a new `refund()` all go
through it; `ResoView` becomes a view again and gains riconciliazione.

### T6 — `EMCheckoutTesting`
**Blocked by:** T5.
A second library product carrying one in-memory adapter, the fixtures and the
deterministic devices. The four hand-rolled test adapters and `TestJSON.swift`
collapse into it. `MockHardware` and `PreviewSupport` traits are removed;
`FiscalDiagnostics` is a separate question and stays.

### T8 — Intents instead of a closure matrix
**Blocked by:** T3, T7.
`CheckoutActions` folds into one intent-taking closure over the runner.
`CheckoutOperation` gains its parameters and becomes the command vocabulary it
already half is.

## Verification

- `swift test --enable-all-traits` stays green at every ticket boundary. The 134
  present tests are the floor; monetary, concurrency, fiscal, mutation and
  riconciliazione tests are preserved, not rewritten to fit new structure.
- Each ticket that merges duplicated rules adds a table test over the merged
  rule, replacing the parallel suites.
- `scripts/docs.sh` builds the DocC catalogue without warnings; the DocC coverage
  test keeps covering every public symbol.
- The app and widgets build for iOS and macOS 27.
- No `#if` trait guard remains in the shipping target except `FiscalDiagnostics`.

## Compatibility policy

Pre-1.0, as in the EMCore redesign: interface breaks are intentional, no
deprecated parallel paths, compiler failures guide the host migration, and the
integrated repository is green at the end of the sequence.
