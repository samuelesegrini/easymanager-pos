# EasyManagerKit 0.1.0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the local 17-manifest graph with one consumer-ready, clean-slate `EasyManagerKit` 0.1.0 distribution whose feature engines are reusable without the app, Supabase, SwiftUI, or raw devices.

**Architecture:** A repository-root manifest defines focused products over a small `EMEssentials` kernel. Feature engines own their values, failures, and external seams; optional UI, hardware/fiscal, and testing targets depend inward. Supabase stays private and portal adapters stay in incubation.

**Tech Stack:** Swift 6.3 language mode, Swift Package Manager, Swift Testing, DocC, shell verification, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-08-24-easymanager-kit-0.1.0-design.md`

## Global Constraints

- Backward compatibility is deliberately ignored.
- Do not migrate or repair the app in this plan.
- Root Swift package has no external dependencies.
- Swift tools and language mode are 6.3 with strict memory safety, `InternalImportsByDefault`, and warnings as errors.
- Package minimums are iOS 17 and macOS 14; newer UI is declaration-availability annotated.
- Headless feature targets do not import SwiftUI, EMDesignSystem, EMCoreDomain, Supabase, EMFiscalIT, or raw hardware protocols.
- Existing user DocC edits are preserved when manifests are consolidated.
- Tests observe public product interfaces and real adapter seams.
- Do not tag or push; commit implementation to the current `refactor-pacchetti` branch.

---

### Task 1: Freeze architecture and add failing release-shape checks

**Files:**
- Create: `Tests/Architecture/PackageArchitectureTests.swift`
- Create: `scripts/check_package_architecture.sh`
- Modify: `scripts/verify.sh`

**Interfaces:**
- Consumes: the architecture spec above.
- Produces: `check_package_architecture.sh`, a stable command used by CI and final verification.

- [ ] **Step 1: Add checks that require one root manifest, forbid nested public manifests, reject Supabase from the root dependency graph, reject incubator products, and reject forbidden headless imports.**
- [ ] **Step 2: Run `./scripts/check_package_architecture.sh` and verify it fails because the root manifest and product graph do not yet exist.**
- [ ] **Step 3: Add a Swift Testing target whose tests validate `ResourceUpdate` behavior and public product imports once the root package exists.**
- [ ] **Step 4: Commit the red architectural contract with the spec and plan.**

### Task 2: Establish the repository-root distribution

**Files:**
- Create: `Package.swift`
- Create: `Sources/EMEssentials/ResourceUpdate.swift`
- Create: `Sources/EMEssentials/MutationDisposition.swift`
- Create: `Tests/EMEssentialsTests/ResourceUpdateTests.swift`
- Delete: `Packages/*/Package.swift`

**Interfaces:**
- Produces: `EMEssentials.MutationDisposition`, `EMEssentials.ResourceUpdate`, and all products in the spec product graph.

- [ ] **Step 1: Add failing `EMEssentialsTests` for current/stale mapping and newest-only stream forwarding.**
- [ ] **Step 2: Run `swift test --filter EMEssentialsTests` and verify missing-target or missing-type failure.**
- [ ] **Step 3: Add the root manifest with common strict settings and explicit target paths; initially include existing feature sources while later tasks remove forbidden edges.**
- [ ] **Step 4: Implement the two `EMEssentials` values and stream mapping exactly as specified.**
- [ ] **Step 5: Delete nested manifests after their target/product/resource declarations have been represented at the root.**
- [ ] **Step 6: Run `swift test --filter EMEssentialsTests` and `swift package dump-package`; verify both pass.**
- [ ] **Step 7: Commit the distribution foundation.**

### Task 3: Move technical shared vocabulary out of EMCore and presentation

**Files:**
- Modify: feature `*Data.swift` files under `Packages/EMFloorPlanManager`, `EMKitchenDisplay`, `EMInventoryManager`, `EMLoyalty`, `EMOrderTaking`, `EMReservations`, and `EMCheckout`.
- Modify: matching testing adapters and tests.
- Delete from reusable targets: uses of `EMCoreError`, `FallimentoLeggibile`, and `EsitoDiPersistenza`.

**Interfaces:**
- Consumes: `EMEssentials.MutationDisposition` and `ResourceUpdate`.
- Produces: feature-owned `Error & Sendable & Equatable` failures with diagnostic cases and mutation disposition, but no display message.

- [ ] **Step 1: Add public-interface tests proving each feature failure can be handled without importing EMCoreDomain or EMDesignSystem.**
- [ ] **Step 2: Run the focused tests and verify forbidden imports/types fail the architecture check.**
- [ ] **Step 3: Replace shared backend/presentation failure vocabulary with feature-owned failures and `EMEssentials` freshness/mutation values.**
- [ ] **Step 4: Remove the EMCore error translators and live adapters from reusable targets.**
- [ ] **Step 5: Update deterministic adapters to throw feature failures directly.**
- [ ] **Step 6: Run the focused feature data tests and the architecture check.**
- [ ] **Step 7: Commit feature-owned technical seams.**

### Task 4: Make Floor Plan and Reservations own their domain values

**Files:**
- Rename module directory: `Packages/EMFloorPlanManager` to `Packages/EMFloorPlan`.
- Create: `Packages/EMFloorPlan/Sources/EMFloorPlan/FloorPlanModels.swift`.
- Create: `Packages/EMReservations/Sources/EMReservations/ReservationModels.swift`.
- Modify: Floor Plan and Reservations engines, testing adapters, DocC, and tests.

**Interfaces:**
- Produces: `Room`, `FloorTable`, `FloorPlanSnapshot`, `Reservation`, `ReservationStatus`, `ReservationTable`, and `ReservationAgenda` owned by their feature modules.

- [ ] **Step 1: Add failing public behavior tests for a floor snapshot update and reservation agenda lifecycle using only feature-owned values.**
- [ ] **Step 2: Run the two focused suites and verify missing feature-owned models.**
- [ ] **Step 3: Implement the models with public initializers, Codable/Sendable/Equatable behavior, and no database-view commentary or package-only initializers.**
- [ ] **Step 4: Change `FloorPlanData` and `ReservationsData` to use the new models; delete EMCore adapters and imports.**
- [ ] **Step 5: Update deterministic adapters and existing behavior tests.**
- [ ] **Step 6: Run `swift test --filter 'EMFloorPlan|EMReservations'` and the architecture check.**
- [ ] **Step 7: Commit the two independent feature engines.**

### Task 5: Make Inventory, Loyalty, and Kitchen own their domain values

**Files:**
- Rename module directory: `Packages/EMInventoryManager` to `Packages/EMInventory`.
- Create: `Packages/EMInventory/Sources/EMInventory/InventoryModels.swift`.
- Create: `Packages/EMLoyalty/Sources/EMLoyalty/LoyaltyModels.swift`.
- Create: `Packages/EMKitchenDisplay/Sources/EMKitchenDisplay/KitchenModels.swift`.
- Modify: the three engines, testing adapters, DocC, and tests.

**Interfaces:**
- Produces: inventory snapshots/movements/lots, loyalty customers/settings/overview, and kitchen lines/status/snapshots owned by their feature modules.

- [ ] **Step 1: Add failing public behavior tests for stock mutation disposition, loyalty point arithmetic, and kitchen line advancement.**
- [ ] **Step 2: Run the focused suites and verify missing feature-owned models.**
- [ ] **Step 3: Implement public models and local invariants, including feature-owned date coding for inventory lots.**
- [ ] **Step 4: Change data interfaces and engines to use local models and remove EMCore/design imports.**
- [ ] **Step 5: Update deterministic adapters and existing tests.**
- [ ] **Step 6: Run `swift test --filter 'EMInventory|EMLoyalty|EMKitchenDisplay'` and the architecture check.**
- [ ] **Step 7: Commit the three independent feature engines.**

### Task 6: Make Order Taking own menu, order, and delivery vocabulary

**Files:**
- Create: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderModels.swift`.
- Create: `Packages/EMOrderTaking/Sources/EMOrderTaking/MenuModels.swift`.
- Modify: `OrderTakingData.swift`, `OrderDraft.swift`, `OrderDelivery.swift`, testing adapters, DocC, and tests.

**Interfaces:**
- Produces: `MenuItem`, `PriceList`, `Order`, `OrderLine`, `OrderLineStatus`, `OrderDraft`, delivery actions/outcomes, and feature-owned data failures.

- [ ] **Step 1: Add failing public tests for catalog loading, frozen price-list selection, draft repricing, durable enqueue, and replay outcome.**
- [ ] **Step 2: Run focused Order Taking tests and verify the new models are absent.**
- [ ] **Step 3: Move the required menu/order vocabulary into Order Taking with public construction and invariants.**
- [ ] **Step 4: Remove EMCoreDomain and EMDesignSystem from the engine interface and delete live EMCore forwarding adapters.**
- [ ] **Step 5: Update deterministic adapters and replace tests that only assert forwarding with behavior tests at the engine interface.**
- [ ] **Step 6: Run `swift test --filter EMOrderTaking` and the architecture check.**
- [ ] **Step 7: Commit the deep Order Taking engine.**

### Task 7: Make Checkout own checkout vocabulary and depend only on feature values

**Files:**
- Create: `Packages/EMCheckout/Sources/EMCheckout/CheckoutModels.swift`.
- Modify: Checkout store interfaces, model, arithmetic/policy files, testing adapters, DocC, and tests.
- Delete: `CheckoutEMCoreAdapters.swift`.

**Interfaces:**
- Consumes: `EMMoney`, Order Taking order/menu values, Loyalty customer/settings values.
- Produces: checkout-owned payments, fiscal document records, data failures, actions, outcomes, and store seams.

- [ ] **Step 1: Add failing public tests that construct and run Checkout with deterministic stores without EMCoreDomain.**
- [ ] **Step 2: Run focused Checkout tests and verify the public import and missing value failures.**
- [ ] **Step 3: Implement checkout-owned payment and fiscal record values and change store seams to use them.**
- [ ] **Step 4: Remove EMCoreDomain imports and live adapters; import Order Taking and Loyalty only where their public values are part of Checkout behavior.**
- [ ] **Step 5: Update deterministic adapters and preserve arithmetic, concurrency, reconciliation, fiscal-stamping, and loyalty-redemption behavior tests.**
- [ ] **Step 6: Run `swift test --filter EMCheckout` and the architecture check.**
- [ ] **Step 7: Commit the backend-neutral Checkout data engine.**

### Task 8: Split SwiftUI from every feature engine

**Files:**
- Create target directories `Sources/EMFloorPlanUI`, `EMOrderTakingUI`, `EMKitchenDisplayUI`, `EMInventoryUI`, `EMLoyaltyUI`, `EMReservationsUI`, and `EMCheckoutUI` under their feature folders.
- Move every SwiftUI/presentation file and feature presentation mapping to the matching UI directory.
- Move feature localization and UI DocC to the UI target when strings describe presentation.

**Interfaces:**
- Consumes: feature engine public interfaces.
- Produces: optional UI products with no reverse dependency from an engine.

- [ ] **Step 1: Add a failing architecture assertion that headless target source directories contain no SwiftUI or EMDesignSystem import.**
- [ ] **Step 2: Run the architecture check and capture the existing violations.**
- [ ] **Step 3: Move UI and presentation files, changing internal engine members needed by sibling targets to `package` only when UI projection cannot use the public interface.**
- [ ] **Step 4: Add availability annotations to declarations that use Glass APIs while retaining package iOS 17/macOS 14 minimums.**
- [ ] **Step 5: Run all feature engine tests, build every UI product, and run the architecture check.**
- [ ] **Step 6: Commit optional SwiftUI products.**

### Task 9: Replace raw Checkout hardware with feature-owned ports

**Files:**
- Create: `Packages/EMCheckout/Sources/EMCheckout/CheckoutPaymentAuthorizing.swift`.
- Create: `Packages/EMCheckout/Sources/EMCheckout/CheckoutFiscalIssuing.swift`.
- Create: `Packages/EMCheckout/Sources/EMCheckoutFiscalIT/HardwareCheckoutAdapters.swift`.
- Modify: Checkout model/payment/fiscal workflow and deterministic devices.

**Interfaces:**
- Produces: `CheckoutPaymentAuthorizing.authorize(_:)`, `CheckoutFiscalIssuing.issue(_:)`, feature-owned request/outcome values, and HardwareHub adapters.

- [ ] **Step 1: Add failing engine tests for approved/declined/cancelled electronic authorization and successful/uncertain fiscal issuance using deterministic feature adapters.**
- [ ] **Step 2: Add a failing shared-device test proving two Checkout issuances through one HardwareHub never overlap.**
- [ ] **Step 3: Replace raw `PaymentDevice` and `FiscalDevice` constructor parameters with the two feature-owned ports.**
- [ ] **Step 4: Move EMFiscalIT mapping and HardwareHub calls into `EMCheckoutFiscalIT`; route payment and fiscal commands through hub methods.**
- [ ] **Step 5: Remove EMHardwareKit and EMFiscalIT imports from the engine.**
- [ ] **Step 6: Run Checkout, CheckoutFiscalIT, HardwareKit, and FiscalIT tests plus the architecture check.**
- [ ] **Step 7: Commit routed Checkout adapters.**

### Task 10: Replace raw Order Taking printing and feature scanner coupling

**Files:**
- Create: `Packages/EMOrderTaking/Sources/EMOrderTaking/OrderPrinting.swift`.
- Create: `Packages/EMOrderTaking/Sources/EMOrderTakingHardware/HardwareOrderPrinter.swift`.
- Modify: Order submission and print builder.
- Modify: Inventory and Loyalty UI scanner wiring.

**Interfaces:**
- Produces: `OrderPrinting.print(_:)`, `OrderPrintTicket`, and a HardwareHub adapter.

- [ ] **Step 1: Add a failing Order Taking behavior test proving submission prints through `OrderPrinting` without importing HardwareKit.**
- [ ] **Step 2: Add a failing HardwareHub test proving two print submissions to one department serialize.**
- [ ] **Step 3: Implement the feature printing seam and translate tickets in `EMOrderTakingHardware`.**
- [ ] **Step 4: Move scanner imports to optional UI products so Inventory and Loyalty engines stay headless.**
- [ ] **Step 5: Narrow ordinary raw HardwareHub accessors to package scope while retaining routed public commands and driver registration.**
- [ ] **Step 6: Run Order Taking, Inventory, Loyalty, HardwareKit, and adapter tests plus the architecture check.**
- [ ] **Step 7: Commit unavoidable routed hardware seams.**

### Task 11: Remove vendor leakage from Money and preserve the hardware/fiscal chain

**Files:**
- Modify: `Packages/EMMoney/Sources/EMMoney/Money.swift`.
- Create: `Packages/EMEpsonEPOS/Sources/EMEpsonEPOS/EpsonMoneyXML.swift`.
- Modify: Epson serialization tests and Money tests.

**Interfaces:**
- Produces: vendor-neutral Money formatting and Epson-owned XML encoding.

- [ ] **Step 1: Add a failing Epson test with independent literal XML output and an architecture check rejecting Epson vocabulary in EMMoney.**
- [ ] **Step 2: Move XML encoding to EMEpsonEPOS without changing fiscal cent arithmetic.**
- [ ] **Step 3: Run EMMoney, HardwareKit, FiscalIT, and EMEpsonEPOS tests.**
- [ ] **Step 4: Commit vendor-neutral foundations.**

### Task 12: Move speculative integrations to incubation

**Files:**
- Move: `Packages/EMIntegrationsKit`, `EMDeliverect`, `EMTheFork`, and `EMGoogleReserve` to `Incubator/Integrations/`.
- Create: `Incubator/Integrations/README.md`.
- Modify: scripts and docs that enumerate public products.

**Interfaces:**
- Produces: no public Swift product; documents exact graduation criteria.

- [ ] **Step 1: Run the architecture check and verify it rejects integration products or manifests.**
- [ ] **Step 2: Move the source and fixtures without changing the live Edge Functions.**
- [ ] **Step 3: Document real-consumer, partner-contract, authentication, replay, and end-to-end requirements.**
- [ ] **Step 4: Run the architecture check and edge-function checks.**
- [ ] **Step 5: Commit integration incubation.**

### Task 13: Add real public consumer fixtures and package documentation

**Files:**
- Create: `Fixtures/Consumers/Package.swift` and one executable source per public product family.
- Create: `README.md`, `LICENSE`, `CHANGELOG.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md` updates/files.
- Create/update: root DocC catalog and product documentation routing.
- Modify: `scripts/docs.sh`.

**Interfaces:**
- Produces: public-only examples and the documented 0.1.0 contract.

- [ ] **Step 1: Add consumer fixtures with ordinary imports and no `@testable`; run them before their manifest dependencies are complete and verify failure.**
- [ ] **Step 2: Wire fixtures to the root package and make every example compile.**
- [ ] **Step 3: Add installation, product-selection, platform/toolchain, stability, support, and app-migration documentation.**
- [ ] **Step 4: Add Apache-2.0 text with a clear pre-tag owner-review note in the release checklist.**
- [ ] **Step 5: Build DocC for every public product and run consumer fixtures.**
- [ ] **Step 6: Commit public documentation and consumer proof.**

### Task 14: Add CI and final release verification

**Files:**
- Create: `.github/workflows/easymanager-kit.yml`.
- Modify: `scripts/verify.sh`, `scripts/docs.sh`, and architecture checks.
- Create: `docs/releases/0.1.0-checklist.md`.

**Interfaces:**
- Produces: one local/CI release gate and an auditable checklist.

- [ ] **Step 1: Add CI jobs for root tests, release builds, consumer fixtures, architecture checks, and DocC.**
- [ ] **Step 2: Run `swift package dump-package`, focused typechecks, all root tests, release builds, consumer fixtures, architecture checks, and documentation.**
- [ ] **Step 3: Run `./scripts/verify.sh` once as the full final suite; record any environment-only block accurately.**
- [ ] **Step 4: Inspect `git diff --check`, `git status`, the staged diff, and the public dependency graph.**
- [ ] **Step 5: Commit release automation and the checklist.**

### Task 15: Required code review, remediation, and final commit

**Files:**
- Modify only files identified by the required review.

**Interfaces:**
- Consumes: complete implementation and verification evidence.
- Produces: reviewed current-branch history with no known correctness or architecture defect in scope.

- [ ] **Step 1: Invoke the `code-review` skill against the pre-implementation commit.**
- [ ] **Step 2: Rank findings, add a failing regression test for each accepted behavioral finding, and make it pass.**
- [ ] **Step 3: Re-run affected focused suites and the full final release gate.**
- [ ] **Step 4: Commit review remediation on the current branch.**
- [ ] **Step 5: Report exact commits, checks passed, checks blocked, deliberate app breakage, and the next app-migration seam.**
