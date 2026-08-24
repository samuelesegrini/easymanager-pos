---
status: accepted
date: 2026-08-22
amended: 2026-08-23
---

# Keep Supabase behind EMCore's public seam

For the `0.1.0` release, Supabase remains EMCore's live persistence
implementation and is not part of the library's public identity or interface.

**Amended 2026-08-23.** The original text said `EMCore` remains *one* public
library product. It no longer does, and the reason is worth recording. The
package now ships three products from three targets:

- `EMCoreDomain` — the domain vocabulary, the domain modules, `EMCoreError`,
  typed observation, and the repair policy. **No dependencies.**
- `EMCore` — `EMCoreClient`, its configuration, and the Supabase adapters.
  Depends on `EMCoreDomain` and on supabase-swift.
- `EMCoreTesting` — the deterministic doubles.

The seven feature packages consume `EMCoreDomain`. None of them ever named
`EMCoreClient`: they used EMCore for `Order`, `MenuItem`, the domain modules
their own adapters wrap, and the failure vocabulary. Taking the whole product
made every one of them compile and link supabase-swift for code they never
call. A clean build of EMKitchenDisplay now produces four modules —
`EMCoreDomain`, `EMDesignSystem`, `EMMoney`, and itself — and no Supabase.

**What this does not do.** `Package.resolved` still pins supabase-swift for
those packages: SwiftPM resolves at package granularity, not product
granularity, so depending on any product of the `EMCore` package pulls its
dependencies into the resolution graph. Dropping the pin would require
`EMCoreDomain` to be a separate SwiftPM package, and `package` access does not
span packages — the twelve backend interfaces would have to become `public`,
which is exactly what this ADR forbids. Build and link separation is what is
available without reopening that decision, and it is what was taken.

`EMCore` exposes domain values and deep domain modules. Each public module is a
vendor-neutral facade under `Domain/` that delegates through an internal backend
interface to an internal adapter under `Implementation/Supabase`. Feature
packages own the smallest `Sendable` interfaces they consume. Live construction
hides the concrete client, repository adapters, wire representations,
observation channels, and failure translation inside EMCore's implementation.

This keeps the package useful out of the box without creating an
`EMCoreSupabase` product, publishing a generic database interface that mirrors
PostgREST, or moving the live implementation into the host app.

## Consequences

- `SupabaseClient`, `JSONObject`, and vendor failures cannot appear in public
  declarations, and EMCore must stop re-exporting Supabase.
- Feature packages receive their data interfaces through explicit dependency
  injection. EMCore's public domain modules may act as live adapters without
  exposing how they are implemented.
- Supabase repositories, wire payloads, table and RPC names, realtime channels,
  authentication storage, and client construction remain implementation
  details.
- An alternate backend may implement the same feature interfaces without
  changing feature code. A second public persistence product is not required
  before a real second implementation exists.
- Backend replaceability is a seam property, not a promise to ship several
  database integrations in `0.1.0`.
- The internal backend interface is a test seam, not a public extension point.
  It exists so EMCore's own deterministic suite can drive its domain modules
  through scripted adapters; it is never exported. Since the target split it is
  declared `package` rather than `internal`, which is the same guarantee across
  one more target: visible to `EMCore` and `EMCoreTesting`, invisible outside
  the package.
- A host constructs the client once at its composition root and injects the
  individual module or feature interface each screen consumes. `EMCoreClient`
  itself does not travel into presentation code.
- The library does not publish generic `Database`, query-builder, table, or RPC
  abstractions. A future implementation instead satisfies the same domain
  operations and their contract tests.
- A local offline store is an outbox and cache, not a second authoritative
  database. Its durability, replay, and reconciliation semantics remain
  explicit even if its storage mechanism changes.
