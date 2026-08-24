# EasyManagerKit 0.1.0 Clean-Slate Architecture

**Status:** Approved for implementation on 2026-08-24.

**Source:** `/tmp/architecture-review-20260824-094046.html`

## Goal

Ship the reusable EasyManager code as a professional Swift package that an
external developer can resolve, understand, test, and adopt without the
EasyManager app, Supabase, Italian fiscal hardware, or first-party SwiftUI.
Backward compatibility is deliberately out of scope. The app is migrated only
after the package contract is stable.

## Distribution topology

`Package.swift` at the repository root defines the public `EasyManagerKit`
distribution and its `0.1.0` products. The root manifest has no remote
dependencies. Products are focused import and compilation modules that share one
version because they are developed and verified as one library.

The existing Supabase implementation is not a public `0.1.0` product. It remains
private, depends downstream on feature-owned interfaces, and is migrated with the
app in a later change. It must never be selected by resolving EasyManagerKit.

`EMIntegrationsKit`, `EMDeliverect`, `EMTheFork`, and `EMGoogleReserve` move to
`Incubator/Integrations`. They are not products in the root manifest. A vendor
adapter graduates only with a real consumer, an official partner contract,
authentication/signature rules, and deployed contract verification.

## Product graph

```text
EMEssentials
EMMoney

EMHardwareKit ----------> EMMoney
EMHardwareKitTesting ---> EMHardwareKit
EMFiscalIT -------------> EMHardwareKit + EMMoney
EMFiscalITTesting ------> EMFiscalIT + EMHardwareKitTesting
EMEpsonEPOS ------------> EMHardwareKit + EMFiscalIT + EMMoney

EMDesignSystem ---------> EMMoney

EMFloorPlan ------------> EMEssentials
EMFloorPlanUI ----------> EMFloorPlan + EMDesignSystem
EMFloorPlanTesting -----> EMFloorPlan

EMOrderTaking ----------> EMEssentials + EMMoney
EMOrderTakingUI --------> EMOrderTaking + EMMoney + EMDesignSystem
EMOrderTakingHardware --> EMOrderTaking + EMHardwareKit
EMOrderTakingTesting ---> EMOrderTaking

EMKitchenDisplay -------> EMEssentials
EMKitchenDisplayUI -----> EMKitchenDisplay + EMDesignSystem
EMKitchenDisplayTesting -> EMKitchenDisplay

EMInventory ------------> EMEssentials
EMInventoryUI ----------> EMInventory + EMDesignSystem + EMHardwareKit + EMMoney
EMInventoryTesting -----> EMInventory

EMLoyalty --------------> EMEssentials + EMMoney
EMLoyaltyUI ------------> EMLoyalty + EMMoney + EMDesignSystem + EMHardwareKit
EMLoyaltyTesting -------> EMLoyalty

EMReservations ---------> EMEssentials
EMReservationsUI -------> EMReservations + EMDesignSystem
EMReservationsTesting --> EMReservations

EMCheckout -------------> EMEssentials + EMMoney + EMOrderTaking + EMLoyalty
EMCheckoutUI -----------> EMCheckout + EMLoyalty + EMMoney + EMDesignSystem
EMCheckoutFiscalIT -----> EMCheckout + EMMoney + EMHardwareKit + EMFiscalIT
EMCheckoutTesting ------> EMCheckout + EMOrderTaking + EMLoyalty + EMMoney
```

Targets declare every module whose types they name directly. These explicit
edges are intentional under `InternalImportsByDefault`; none grants an engine a
dependency on UI, raw hardware, a backend SDK, or an app-owned module.

## Shared kernel

`EMEssentials` owns only technical vocabulary proven across several features:

```swift
public enum MutationDisposition: Sendable, Equatable {
    case notSent
    case mayHaveCommitted
}

public enum ResourceUpdate<Value, Failure>: Sendable
where Value: Sendable, Failure: Error & Sendable {
    case current(Value)
    case stale(Value?, Failure)
}
```

It also owns the existing `map` and `AsyncStream.mapResourceUpdates` behavior.
It must not acquire restaurant entities, backend errors, presentation text, or
vendor types.

`EMMoney` owns money arithmetic and formatting that is independent of a device.
Epson XML serialization moves to `EMEpsonEPOS`.

## Feature ownership

Each headless feature module owns:

- its snapshots and entities;
- its actions and outcomes;
- its stable errors and mutation disposition;
- its invariants and state transitions;
- the smallest persistence or external-operation interface it needs.

Headless feature modules do not import `EMCoreDomain`, `EMDesignSystem`, SwiftUI,
Supabase, `EMFiscalIT`, or raw hardware driver protocols. They do not conform
their failures to presentation protocols and do not publish localized messages.

The feature-owned data interfaces remain the public persistence seams:

- `FloorPlanData`
- `OrderCatalogData` and `OrderSessionData`
- `KitchenData`
- `InventoryData`
- `LoyaltyData`
- `ReservationsData`
- `CheckoutOrderDataStore`, `CheckoutPaymentDataStore`, and
  `CheckoutLoyaltyDataStore`

All `EMCore*Data` adapters are removed from reusable feature targets. The private
Supabase migration later supplies downstream adapters for these interfaces.

## Headless and optional modules

The feature engine is the primary product. SwiftUI views and presentation
mappings live in `*UI` products. Scanner interaction lives in UI/device adapter
products. Printing and fiscal behavior live in hardware/fiscal adapter products.
Testing products contain deterministic adapters and fixtures that use public
feature interfaces only.

Checkout owns two true external seams rather than raw drivers:

```swift
public protocol CheckoutPaymentAuthorizing: Sendable {
    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization
}

public protocol CheckoutFiscalIssuing: Sendable {
    func issue(_ document: CheckoutFiscalDocument) async throws
        -> CheckoutFiscalIssuance
}
```

`CheckoutPaymentAuthorization`, `CheckoutFiscalDocument`, and
`CheckoutFiscalIssuance` are feature-owned values. `EMCheckoutTesting` supplies
deterministic adapters. `EMCheckoutFiscalIT` supplies HardwareHub adapters that
translate to `EMFiscalIT` and route every command through a device lane.

Order Taking owns a printing seam:

```swift
public protocol OrderPrinting: Sendable {
    func print(_ ticket: OrderPrintTicket) async throws
}
```

`EMOrderTakingHardware` translates `OrderPrintTicket` to `PrintDocument` and
calls `HardwareHub.print(_:department:)`. No feature receives or releases a raw
driver.

## Hardware correctness

The Money → HardwareKit → FiscalIT → EpsonEPOS direction remains. Ordinary raw
driver accessors are not public. Extension modules retain package-scoped routed
access needed to add independent drivers. Two feature operations sharing one
physical device must serialize; operations targeting distinct devices may run
in parallel.

No production payment integration is advertised in `0.1.0` because only a mock
adapter exists today.

## Manifest and platform contract

- Swift tools version: 6.3.
- Swift language mode: 6.3.
- Strict memory safety enabled.
- `InternalImportsByDefault` enabled.
- Warnings are errors for first-party targets.
- Package minimums: iOS 17 and macOS 14.
- Newer UI is availability-annotated at the declaration that requires it.
- Default localization: Italian.
- No path, branch, revision, or remote dependency in the tagged root manifest.
- No accidental `public import` of another first-party module.

## Release contract

The repository contains Apache-2.0 license text, README, CHANGELOG,
CONTRIBUTING, SECURITY, CODE_OF_CONDUCT, package DocC, and a stability policy.
The license choice is provisional until the owner reviews it before tagging.

CI and local verification must prove:

1. `swift package dump-package` succeeds from the repository root.
2. Every regular and test target builds with the declared settings.
3. Deterministic package tests pass.
4. Consumer fixtures import only public products without `@testable`.
5. The root dependency graph contains no Supabase package.
6. Architecture checks reject forbidden imports and nested public manifests.
7. DocC builds for every public product selected by the documentation script.
8. Hardware lane tests prove shared-device serialization.
9. No integration-incubator target is present in the public manifest.

The app build is explicitly not a `0.1.0` package release gate in this change.
The repository must state that the app composition migration follows the package
release contract and intentionally has no compatibility shim.
