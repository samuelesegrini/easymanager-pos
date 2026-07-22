# Plan 3 final correction report

Reviewed base: `f3a642188238bf06edd3b9557380f6877df85258`.

Correction commit: `e49a5458cccdfa9eaac339691baaa7d3e692d5f9`
(`fix(plan-3): make order submission atomic and verifiable`). The commit contains
the exact trailer `Co-Authored-By: Claude Fable 5 <noreply@anthropic.com>`.

No push, merge, branch deletion, or worktree cleanup was performed.

## Implementation

### Transactional and idempotent persistence

- Added `order_submissions`, `order_lines.submission_id`, RLS, indexes, and
  authenticated-write revocations in `00003_orders.sql`.
- Added the fixed-search-path, `SECURITY DEFINER` `submit_order` RPC. It checks the
  caller role and input shape, serializes concurrent retries by submission UUID,
  returns already persisted rows on retry, opens/reuses the order and inserts every
  line in one PostgreSQL transaction, and returns authoritative `order_lines` rows.
- Replaced the client `openOrder` + direct `addLines` submission boundary with
  `OrderRepository.submitOrder(...) -> [OrderLine]`.
- Kept `openOrder` only for its standalone table-opening/concurrency contract.
- Made `OrderLine` publicly constructible for feature-level authoritative-row tests.

### Authoritative print and draft semantics

- `OrderSubmissionDependencies` now exposes one batch `submit` closure.
- `OrderSubmissionService` sends `SubmissionBatch.id` once, rejects an empty
  authoritative response, builds jobs only from returned server snapshots, completes
  the captured draft snapshot before printing, and continues after individual
  department print failures.
- `OrderDraft` retains the failed batch UUID and exact snapshot for retry. Successful
  completion removes only captured content, preserving new or merged quantities added
  after the send started.
- `OrderPrintBuilder` consumes `[OrderLine]` and therefore uses server-provided name,
  department, variants, note, course, and quantity.

### UI and app flow

- The sending state announces exactly `Invio comanda in corso`.
- Back/dismiss, compact summary action, quantity changes, removal, configuration form,
  configuration cancellation, and add action are disabled while sending.
- A saved result always refreshes the floor. Navigation dismisses only when the draft
  is empty; otherwise the order remains open with
  `Comanda salvata. Restano righe da inviare.` (also appended to print failures).
- A successful `SalaFlowModel.load()` clears a stale prior load error.

### Variant identity and verification harnesses

- PostgreSQL duplicate detection now groups the complete JSONB pair, rejecting only an
  exact `(name, price_delta_cents)` duplicate and allowing the same name at different
  deltas when both pairs exist in the menu.
- `check_orders_db.sh` proves grants/RLS, idempotent row identity, no duplicate insert,
  full rollback and reuse of the same UUID, exact-pair rejection,
  same-name/different-delta success, snapshot pricing, sold-out/shape/role failures,
  and status-only mutation. Its rollback assertion is submission-scoped and remains
  valid after integration tests have left historical closed rows.
- The concurrency harness labels winner/loser sessions, keeps the winner transaction
  open, observes the loser with `wait_event_type = 'Lock'`, reaps both PIDs, preserves
  exit status, and proves the UUIDs match.
- `verify.sh` runs `check_db.sh` plus all four order harnesses before EMCore integration.
- Both Swift test gates have bounded waits and explicit timeout tests.
- The tracked execution plan now shows the RPC boundary, checked draft arithmetic,
  batched completion, authoritative printing, structured variant identity, navigation
  policy, current counts, and the complete verification command set.

## Files changed

- Database and gates: `supabase/migrations/00003_orders.sql`, `scripts/check_db.sh`,
  `scripts/check_orders_db.sh`, `scripts/check_open_order_concurrency.sh`,
  `scripts/check_order_line_lock.sh`, `scripts/check_order_harness_cleanup.sh`,
  `scripts/verify.sh`.
- EMCore: `OrderModels.swift`, `OrderRepository.swift`,
  `OrderRepositoryIntegrationTests.swift`.
- OrderTaking: `OrderDraft.swift`, `OrderPrintBuilder.swift`,
  `OrderSubmissionService.swift`, `OrderTakingView.swift`, and the three changed test
  files.
- App: `SalaFlowModel.swift`, `SalaHomeView.swift`, `SalaFlowModelTests.swift`.
- Documentation:
  `docs/superpowers/plans/2026-07-22-easymanager-plan-3-sala-comande.md`.

## RED evidence

Focused failing checks were captured before their implementations:

```bash
cd Packages/OrderTaking
swift test --filter OrderSubmissionServiceTests
```

Result: compilation failed because the new `submit` dependency argument did not exist
and the old `openOrder`/`addLines` arguments were still required.

```bash
cd Packages/EMCore
swift test --filter OrderRepositoryIntegrationTests
```

Result: compilation failed because `OrderRepository.submitOrder` did not exist.

```bash
./scripts/check_orders_db.sh
```

Result: failed with `relation "order_submissions" does not exist`.

Source-structure assertions against the reviewed head also failed because
`check_open_order_concurrency.sh` lacked winner/loser labels and lock-wait observation,
`verify.sh` omitted the order harnesses, and both Swift gates had unbounded waits.

During the final full-gate sequence, two further RED results exposed environmental and
harness issues:

```bash
EM_IT=1 ./scripts/verify.sh
```

First result: the pre-existing `RealtimeIntegrationTests.receivesMenuItemUpdate`
timed out after 20 seconds. Realtime logs showed tenant/replication initialization
starting only when that test connected. The unchanged focused retry then passed:

```bash
cd Packages/EMCore
EM_IT=1 swift test --filter RealtimeIntegrationTests
```

Result: 1 test passed in 1.474 seconds.

The next full run reached the new DB layer and failed with
`riga precedente al fallimento non rollbackata`: the harness was counting unrelated
historical Margherita rows from preceding integration tests. The assertion was narrowed
to `v_failed_submission`; running `./scripts/check_orders_db.sh` against that same dirty
database then returned `ORDER DB OK`.

## Focused GREEN evidence

```bash
cd Packages/OrderTaking
swift test --filter \
  'printingUsesOnlyAuthoritativeServerSnapshots|databaseFailurePreservesEditsAndRetriesTheSameSubmissionIdentity|submissionGateTimesOutInsteadOfHanging'
```

Result: 3 tests passed.

```bash
cd Packages/OrderTaking
swift test
```

Result: 37 tests passed: 12 draft, 7 print, 12 submission, and 6 view-state tests.

```bash
cd Packages/EMCore
swift test
EM_IT=1 swift test --filter OrderRepositoryIntegrationTests
```

Result: 20 non-integration tests passed; then all 4 repository integration tests
passed against local Supabase.

```bash
./scripts/check_db.sh
./scripts/check_orders_db.sh
./scripts/check_open_order_concurrency.sh
./scripts/check_order_line_lock.sh
./scripts/check_order_harness_cleanup.sh
```

Results: `DB OK`, `ORDER DB OK`, `OPEN ORDER CONCURRENCY OK: <uuid>`,
`ORDER LINE LOCK OK`, and `ORDER HARNESS CLEANUP OK`.

```bash
xcodegen generate
xcodebuild -project EasyManager.xcodeproj -scheme EasyManager \
  -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M4),OS=18.0' \
  -only-testing:EasyManagerTests test
```

Result: 11 app tests passed and `TEST SUCCEEDED`.

## Full verification

Final command:

```bash
EM_IT=1 ./scripts/verify.sh
```

Final result:

- all six package suites passed (`EMCore` 20, `EMDesignSystem` 1,
  `EMEpsonEPOS` 20, `EMHardwareKit` 6, `FloorPlanManager` 4,
  `OrderTaking` 37);
- generic iOS Simulator build ended `BUILD SUCCEEDED`;
- `DB OK` and `ORDER DB OK`;
- `OPEN ORDER CONCURRENCY OK: 5683d54e-a48f-400c-981d-6f8e4a15350b`;
- `ORDER LINE LOCK OK` and `ORDER HARNESS CLEANUP OK`;
- final EMCore integration run passed 20 tests, including all four order repository
  tests and Realtime;
- final line: `VERIFY OK`.

## Simulator and database evidence

The exact `iPad Pro 11-inch (M4)`, iOS 18.0 simulator
`D296B630-B786-4265-9713-F6D769794BC4` was booted. The verified app was installed and
launched as `com.easymanager.app` (latest launch PID `28243`). A read-only simulator
screenshot confirmed the live app at `CONFIGURA POSTAZIONE` with the credential form.

The interactive attempt remains blocked. Computer Use returned exactly
`Computer Use permissions are not granted` for
`com.apple.CoreSimulator.SimulatorTrampoline`. Therefore no credential/PIN, table,
variant/note/course, send, print-failure banner, or orange-table gesture was performed
or claimed.

The requested read-only DB inspection was still run. The latest rows were automated
integration artifacts, including `Margherita`, quantity `2`, price `1050`, Bufala,
note `ben cotta`, course `1`, status `inviata`, with a closed order. They are not the
requested simulator row (`quantity 1`, course 2) and are explicitly not claimed as
interactive E2E/DB evidence.

## Self-review

- Security: the RPC has a fixed search path, explicit role check, no PUBLIC/anon
  execution, and authenticated users cannot insert orders, submissions, or lines
  directly. RLS remains enabled on every application table.
- Atomicity/idempotency: the submission UUID is a database primary key; the advisory
  transaction lock serializes concurrent retries; any line error aborts the complete
  statement; a retry returns only rows tied to that UUID.
- Authority: client input contains no name/price/department and print jobs consume
  only server-returned rows.
- Reentrancy: the draft owns one active snapshot and retains the failed identity;
  completion preserves post-snapshot additions and merged quantities.
- UI: order-changing controls and order-abandoning navigation are disabled while
  sending; saved-with-remaining stays on the order screen.
- Harnesses: background PIDs are killed/reaped on every exit path, cleanup preserves
  original status, overlap is observed rather than inferred, and DB assertions are
  independent of prior closed fixtures.
- Boundaries: `FloorPlanManager` and `OrderTaking` still do not import each other; no
  new product scope or dependency was introduced.
- Git: `git diff --check` and shell syntax checks passed before commit; the requested
  branch/worktree are preserved locally.

## Concerns

1. Interactive simulator/DB evidence is still unavailable until macOS grants Computer
   Use permission to the simulator trampoline. Launch and screenshot are proven;
   gestures are not.
2. The existing Realtime integration test can lose its first event while the local
   Realtime tenant/replication process cold-starts. It passed after readiness and in
   the final full verification; no production or test source was changed for that
   unrelated transient.

## Follow-up re-review corrections

Follow-up implementation commit: `c8ac0b5` (`fix(db): reject null order submission
batches`), with the required co-author trailer. No push or merge was performed.

### Findings closed

- Important: `submit_order(..., p_lines => NULL)` previously bypassed
  `jsonb_typeof`/`jsonb_array_length` because SQL NULL makes the compound predicate
  unknown rather than true. The RPC now checks `p_lines is null` before the advisory
  lock, `open_order`, or submission insert.
- Minor: `check_order_line_lock.sh` previously inferred readiness from SQL query text.
  Both readiness checks now require the backend to report
  `wait_event_type = 'Timeout'` and `wait_event = 'PgSleep'`.
- `check_orders_db.sh` now calls the real RPC as an authorized role with SQL NULL,
  proves no open order and no `order_submissions` row exist afterward, then reuses the
  same UUID with a valid non-empty batch and proves one submission and one line exist.
- The Task 1 plan guarantee and SQL example now explicitly reject NULL/empty batches
  before side effects.

### Follow-up RED evidence

After adding the database regression but before changing the RPC:

```bash
./scripts/check_orders_db.sh
```

Result: exit 1 with `ERROR: batch SQL NULL accettato` and
`FAIL: batch SQL NULL non consuma identita o apre ordini`.

Before changing the lock harness:

```bash
rg -U -n \
  "application_name = 'task1_order_line_lock'[\\s\\S]{0,240}wait_event_type = 'Timeout'[\\s\\S]{0,120}wait_event = 'PgSleep'" \
  scripts/check_order_line_lock.sh
```

Result: exit 1 with no match, confirming the backend wait-state assertion was absent.

### Follow-up GREEN evidence

The new migration was applied from a clean local database:

```bash
supabase db reset
```

Result: migrations `00001` through `00003` and seed completed successfully.

Focused regression results:

```bash
./scripts/check_orders_db.sh
./scripts/check_order_line_lock.sh
```

Results: `ORDER DB OK` and `ORDER LINE LOCK OK`. The structural readiness assertion
also matched both `Timeout/PgSleep` predicates, and shell syntax plus
`git diff --check` were clean.

Required focused sequence:

```bash
./scripts/check_db.sh
./scripts/check_orders_db.sh
./scripts/check_order_line_lock.sh
./scripts/check_order_harness_cleanup.sh
```

Result: `DB OK`, `ORDER DB OK`, `ORDER LINE LOCK OK`, and
`ORDER HARNESS CLEANUP OK`.

Final command:

```bash
EM_IT=1 ./scripts/verify.sh
```

Result: all six package suites passed (`EMCore` 20, `EMDesignSystem` 1,
`EMEpsonEPOS` 20, `EMHardwareKit` 6, `FloorPlanManager` 4, `OrderTaking` 37),
the generic simulator build succeeded, every DB/order harness passed (concurrency UUID
`75480455-5313-4399-a2a4-5dd82c99c2f9`), the final 20 EMCore integration tests passed,
and the last line was `VERIFY OK`.

### Follow-up files and self-review

- `supabase/migrations/00003_orders.sql`: explicit SQL NULL guard before all side
  effects.
- `scripts/check_orders_db.sh`: authorized NULL/no-side-effect/same-UUID retry
  regression.
- `scripts/check_order_line_lock.sh`: actual PostgreSQL sleep wait-state readiness.
- `docs/superpowers/plans/2026-07-22-easymanager-plan-3-sala-comande.md`: truthful Task
  1 guarantee and SQL example.

Self-review confirmed the NULL guard precedes the advisory lock and every write; the
regression checks both requested tables before retry and proves the key remains usable;
the lock harness no longer depends on query text; all test transactions roll back their
fixtures. The interactive simulator/DB evidence gap documented above is unchanged—this
follow-up has no app/UI changes and does not claim new gesture evidence.
