# Changelog

All notable changes to EasyManagerKit are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Preview fixtures (`FloorTable.previewMix`, `KitchenLine.preview(_:)`,
  `MenuItem.previewList`, `CustomerPoints.previewList`,
  `Reservation.previewSera` and their companions) move from debug-only
  package API in the `*UI` targets to public API in the matching `*Testing`
  products, so host apps and tests can reuse them in any build configuration.
  The `*UI` targets depend on their `*Testing` product for previews only.

### Fixed

- The manifest uses the Swift 6 language mode instead of the invalid `6.3`
  value, so the package builds with a Swift 6.3 toolchain as documented.
- README local-development path keeps the `easymanager-pos` package identity.

## [0.1.0] - 2026-08-24

### Added

- One root `EasyManagerKit` Swift package with focused foundation, feature,
  SwiftUI, hardware/fiscal adapter, and testing products.
- Backend-neutral feature-owned models, failures, observation values, and
  persistence seams.
- Feature-owned Checkout payment/fiscal ports and Order Taking printing port.
- Public consumer fixtures, package architecture checks, DocC generation, and a
  consolidated release gate.

### Changed

- This is a clean-slate first release. It intentionally provides no source or
  behavioral compatibility with the repository's pre-release local packages.
- Floor Plan and Inventory products use the concise names `EMFloorPlan` and
  `EMInventory`.
- SwiftUI presentation is distributed separately from headless feature engines.
- Epson XML encoding is owned by `EMEpsonEPOS`, not `EMMoney`.
- The private EasyManager app has not yet migrated to this public package API;
  app migration is explicitly outside the 0.1.0 release.

### Removed

- Supabase/EMCore adapters from public feature products.
- Speculative portal integrations from the public distribution; they now live
  under `Incubator/Integrations`.
- All compatibility promises for the pre-0.1 local package layout.

[Unreleased]: https://github.com/samuelesegrini/easymanager-pos/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/samuelesegrini/easymanager-pos/releases/tag/v0.1.0
