# Task 4 — OrderTaking draft report

## Status

Implemented the independent `OrderTaking` package and its actor-isolated,
observable order draft. It supports canonical structured variants, normalized
notes, courses, integer-cent draft totals, quantity removal, clearing, and the
`NewOrderLine` outbound boundary. No persistence, printing, or UI composition
was added.

## TDD evidence

### RED

Initial package-target preflight command:

```sh
cd Packages/OrderTaking && swift test
```

Exit status: `1`

Verbatim output:

```text
warning: 'ordertaking': Source files for target OrderTaking should be located under 'Sources/OrderTaking', 'Sources', or a custom sources path can be set with the 'path' property in Package.swift
error: 'ordertaking': target 'OrderTaking' referenced in product 'OrderTaking' is empty
```

SwiftPM needs one source file before compiling a test target, so an inert
`import Foundation` scaffold was added to the required model source. No draft
implementation existed at that point.

Required failing-test command:

```sh
cd Packages/OrderTaking && swift test
```

Exit status: `1`

Verbatim diagnostic output (relevant first failure):

```text
/Users/zens/.codex/worktrees/plan-3-sala-comande/easymanager/Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift:17:17: error: cannot find 'OrderDraft' in scope
15 |
16 | @MainActor @Test func totalIncludesVariantDeltas() {
17 |     let draft = OrderDraft()
   |                 `- error: cannot find 'OrderDraft' in scope
18 |     draft.add(item("Margherita", 800, "pizzeria"), quantity: 2,
19 |               variants: [bufala])
```

The initial RED run also reported `Money` unavailable because the task's
dependency wording conflicted with the brief. The task owner clarified that
the brief's local `EMHardwareKit` dependency is permitted; the manifest and
test import were then aligned with the brief before the GREEN implementation.

### GREEN

Focused iteration command:

```sh
cd Packages/OrderTaking && swift test --filter totalIncludesVariantDeltas
```

Exit status: `0`; output ended with:

```text
Test totalIncludesVariantDeltas() passed after 0.001 seconds.
Test run with 1 test in 0 suites passed after 0.001 seconds.
```

Final package-suite and dependency-isolation command:

```sh
cd Packages/OrderTaking && swift test && if rg -n 'import FloorPlanManager' Sources; then exit 1; fi
```

Exit status: `0`; output ended with:

```text
Test totalIncludesVariantDeltas() passed after 0.001 seconds.
Test clearEmptiesDraft() passed after 0.001 seconds.
Test newLinesContainOnlyDatabaseInputs() passed after 0.001 seconds.
Test differentVariantsStaySeparate() passed after 0.001 seconds.
Test sameSelectionMergesRegardlessOfVariantOrder() passed after 0.001 seconds.
Test changingQuantityToZeroRemovesLine() passed after 0.001 seconds.
Test differentNotesStaySeparate() passed after 0.001 seconds.
Test run with 7 tests in 0 suites passed after 0.001 seconds.
```

The source scan emitted no matches, so it did not find the forbidden import.

## Files changed

- `Packages/OrderTaking/Package.swift`
- `Packages/OrderTaking/Package.resolved`
- `Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`
- `Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`
- `.superpowers/sdd/task-4-report.md`

## Self-review

- `OrderDraft` is `@MainActor` and `@Observable`; its stored state is publicly
  readable but privately settable, and all mutation APIs are actor-isolated.
- Variant selection becomes `[OrderVariant]` and is sorted by `(name,
  priceDeltaCents)` before both price calculation and the merge-key comparison.
  Equivalent selections in a different input order merge; different variants
  remain separate.
- Unit price is formed with integer cents plus every selected variant delta;
  addition overflow and negative final prices are rejected before a line is
  created. Draft totals remain integer-cent `Money` sums.
- Notes are whitespace-normalized and empty notes become `nil`; notes and
  courses both participate in the semantic merge key, so distinct values do
  not merge.
- `changeQuantity(_:to:)` removes at zero or below. `newLines()` maps only
  `menuItemId`, quantity, variants, note, and course into `NewOrderLine`—it
  does not introduce an order ID or frozen economic fields.
- The manifest contains only the brief's local foundation dependencies
  (`EMCore`, `EMDesignSystem`, `EMHardwareKit`). The source imports no feature
  package and the explicit scan found no `FloorPlanManager` import.
- The package contains only draft state and behavior; persistence, printing,
  UI composition, and speculative APIs were not added.

## Concerns

`EMHardwareKit` is intentionally used for its existing public `Money` type
following the task-owner clarification; it is a local foundation package, not
a feature-to-feature dependency. The final package-suite run emitted three
transient `CoreData: error: Failed to create NSXPCConnection` diagnostics, but
exited `0` and all seven tests passed.

---

## Overflow-safety fix

### Implementation

`OrderDraft` now maintains a validated `draftTotal` rather than recomputing
with trapping arithmetic. `DraftLine.quantity` and its stored line `total` are
externally read-only (`fileprivate(set)`). The only mutations of either value
are in `OrderDraft`, after these explicit non-trapping checks succeed:

- `checkedLineTotal(unitPriceCents:quantity:)` uses
  `multipliedReportingOverflow` for every initial, merged, or changed line.
- `checkedAggregateTotal(for:)` uses `addingReportingOverflow` for every
  prospective collection of line totals.
- Merge quantities use `addingReportingOverflow` before producing their
  prospective line and aggregate totals.

An add, merge, or positive quantity change that fails any check returns
without assigning `items` or `draftTotal`. There is no clamping or saturation.

### RED

Command:

```sh
cd Packages/OrderTaking && swift test --filter oversizedInitialQuantityDoesNotAdd
```

Exit status: `1`

Verbatim relevant output:

```text
Test oversizedInitialQuantityDoesNotAdd() recorded an issue at OrderDraftTests.swift:85:5: Expectation failed: draft.isEmpty
draft.isEmpty → false
```

The failure demonstrated that the previous implementation accepted a
two-cent line at `Int.max` quantity, leaving a future overflowing subtotal in
the draft.

### GREEN

Focused regression commands:

```sh
cd Packages/OrderTaking && swift test --filter oversizedInitialQuantityDoesNotAdd
cd Packages/OrderTaking && swift test --filter mergeQuantityOverflowPreservesExistingLine
cd Packages/OrderTaking && swift test --filter changingQuantityToOverflowPreservesExistingLine
cd Packages/OrderTaking && swift test --filter aggregateTotalOverflowRejectsOtherwiseValidLine
cd Packages/OrderTaking && swift test --filter normalQuantityChangesKeepExpectedTotal
```

Each command exited `0` and ended with:

```text
Test run with 1 test in 0 suites passed after 0.001 seconds.
```

Final package-suite and dependency-isolation command:

```sh
cd Packages/OrderTaking && swift test && if rg -n 'import FloorPlanManager' Sources; then exit 1; fi
```

Exit status: `0`; output ended with:

```text
Test run with 12 tests in 0 suites passed after 0.002 seconds.
```

The source scan emitted no matches, so it did not find the forbidden import.

### Fix files changed

- `Packages/OrderTaking/Sources/OrderTaking/OrderDraft.swift`
- `Packages/OrderTaking/Tests/OrderTakingTests/OrderDraftTests.swift`
- `.superpowers/sdd/task-4-report.md`

### Overflow-safety self-review

- An oversized initial line is rejected before it is appended.
- A merge checks the quantity sum, revised line subtotal, and revised
  aggregate total before assigning either draft state value.
- A quantity change checks its replacement subtotal and aggregate total before
  assigning state; zero-or-less still removes the line using a checked
  prospective aggregate.
- A separately valid line is rejected if it would overflow the aggregate.
- `total` returns only the maintained checked value; it no longer uses
  `DraftLine.total` multiplication or `Money.+` reduction at read time.
- Public callers can read `items`, line quantities, and line totals, but cannot
  mutate them to bypass the invariant. `newLines()` remains limited to the
  database-input boundary.
- The original normal-total test and the new normal quantity-change regression
  still pass, alongside variant, note, course, removal, clear, and isolation
  coverage.

### Fix concerns

None. The rejection policy is intentionally silent because these void APIs
already ignore invalid quantities and courses.
