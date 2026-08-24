# Changelog

All notable changes to EasyManagerKit are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- The private EasyManager app has not yet migrated to the new public package API.

## [0.1.0] - Unreleased

### Added

- One root `EasyManagerKit` Swift package with focused foundation, feature,
  SwiftUI, hardware/fiscal adapter, and testing products.
- Backend-neutral feature-owned models, failures, observation values, and
  persistence seams.
- Feature-owned Checkout payment/fiscal ports and Order Taking printing port.
- Public consumer fixtures, package architecture checks, DocC generation, and a
  consolidated release gate.

### Changed

- Floor Plan and Inventory products use the concise names `EMFloorPlan` and
  `EMInventory`.
- SwiftUI presentation is distributed separately from headless feature engines.
- Epson XML encoding is owned by `EMEpsonEPOS`, not `EMMoney`.

### Removed

- Supabase/EMCore adapters from public feature products.
- Speculative portal integrations from the public distribution; they now live
  under `Incubator/Integrations`.
- All compatibility promises for the pre-0.1 local package layout.

[Unreleased]: https://github.com/samuelesegrini/easymanager-pos/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/samuelesegrini/easymanager-pos/releases/tag/v0.1.0
