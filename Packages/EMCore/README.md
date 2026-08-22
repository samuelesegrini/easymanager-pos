# EMCore 0.1

EMCore is the vendor-neutral domain and live-data library used by EasyManager.
It ships one public Swift product, `EMCore`, with a Supabase implementation kept
behind that product's public interface.

The package is pre-1.0: source-breaking changes may occur until `1.0.0`. Its
baseline is Swift tools 6.3, Swift 6 language mode, iOS 27, and macOS 27.

## Composition

The host resolves configuration explicitly and constructs one shared client:

```swift
import EMCore

let client = try EMCoreClient.live(configuration: EMCoreConfiguration(
    endpoint: URL(string: "https://example.supabase.co")!,
    publicKey: "public-anon-key",
    sessionPersistence: .persistent
))

let orders = client.orders
let checkout = client.checkout
```

EMCore never reads `Bundle.main`, environment variables, App Groups, or preview
state. The host decides how those values are resolved and how invalid
configuration is presented.

The current monorepo consumes `Packages/EMCore` as a local package. For a
standalone release, publish that directory as the package repository root.

## Public contract

- `EMCoreClient` is the only live composition root. Its immutable domain modules
  express orders, menu, tables, kitchen, checkout, loyalty, inventory,
  workforce, stations, devices, integrations, and reservations. Each module is a
  vendor-neutral facade over an internal backend interface; the Supabase adapter
  behind it is never named in a public declaration.
- A host constructs the client once, at its composition root, and hands
  presentation the individual module or feature interface it uses. Passing the
  whole client into views or feature models is not the intended shape.
- Supabase types, table names, RPC parameters, wire helpers, and authentication
  storage are implementation details. Consumers do not import Supabase.
- Public async operations use `throws(EMCoreError)`. Cancellation is explicit;
  mutation failures preserve whether an outcome was definitely not sent or may
  have committed.
- `ResourceUpdate` exposes authoritative snapshots as `current`, or preserves
  the last useful snapshot as `stale` with a typed failure.

## Concurrency

The client, modules, values, failures, and public dependencies are `Sendable`.
EMCore has no global `MainActor` isolation. Internal actors own realtime
lifecycle state; independent reads may execute concurrently; cancelling an
observation cleans up every underlying subscription. Multi-table invalidations
are merged and newest-value buffered, so bursts coalesce into authoritative
reloads instead of exposing transport events. UI models remain isolated in
their owning feature packages.

## Repair safety

`EMCoreError.suggestedRepair`, `EMCoreRepair`, `RepairSafety`, and
`AutoRepairPolicy` provide shared repair vocabulary. Automatic repair is
bounded and permitted only for safe work such as idempotent reads,
one expired-session refresh followed by verification, reconnection, or
reloading an authoritative snapshot.

Payments, fiscal documents, loyalty redemption, discounts, tips, prices,
inventory changes, destructive edits, and outcome-uncertain mutations are not
automatically retried. Their consuming feature must request confirmation or
perform reconciliation. EMCheckout is the reference implementation of this
policy; durable order replay belongs to EMOrderTaking and preserves one stable
submission identifier. The host triggers replay at startup and foreground
activation, while corruption and cleanup incidents stay visible for operator
acknowledgement.

## Other databases

Alternative persistence is supported at feature-owned seams, not through a
generic database abstraction. A consumer can implement `CheckoutOrderDataStore`,
`FloorPlanData`, `KitchenData`, or the EMOrderTaking data interfaces with REST,
SQLite, CloudKit, PostgreSQL, or another service without changing feature
logic. EMCore 0.1 intentionally ships only one live backend. A second backend
belongs here only when a real implementation and shared contract tests exist.

## Verification

```sh
Scripts/test.sh
```

The test script runs the deterministic, external-consumer, and opt-in live
targets explicitly. The deterministic suite is vendor-free; the external
consumer imports only EMCore. Live Supabase integration tests live in their own
target and require the repository's disposable backend harness, so they remain
a separate release gate.

Documentation follows the same path as every other package in this repository:
the `EMCore.docc` catalog lives inside the target, so `xcodebuild docbuild
-scheme EMCore` and the monorepo's `scripts/docs.sh` both produce
`EMCore.doccarchive` without a package-specific command.
