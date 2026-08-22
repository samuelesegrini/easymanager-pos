---
status: accepted
date: 2026-08-22
---

# Keep Supabase behind EMCore's public seam

For the `0.1.0` release, `EMCore` remains one public library product and
Supabase remains its live persistence implementation. Supabase is not part of
the library's public identity or interface.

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
  through scripted adapters; it is never exported.
- A host constructs the client once at its composition root and injects the
  individual module or feature interface each screen consumes. `EMCoreClient`
  itself does not travel into presentation code.
- The library does not publish generic `Database`, query-builder, table, or RPC
  abstractions. A future implementation instead satisfies the same domain
  operations and their contract tests.
- A local offline store is an outbox and cache, not a second authoritative
  database. Its durability, replay, and reconciliation semantics remain
  explicit even if its storage mechanism changes.
