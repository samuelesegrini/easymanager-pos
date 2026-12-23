# EasyManagerKit

EasyManagerKit is a modular Swift package for restaurant operations. It ships
backend-neutral feature engines, optional SwiftUI products, hardware/fiscal
adapters, and deterministic testing products from one versioned distribution.

The repository also contains the private EasyManager app and its Supabase
backend. They are downstream consumers, not dependencies of the public package.
The app consumes the package from the repository root and translates the private
EMCore domain into each feature's own vocabulary in `App/Adapters`.

> **Latest release:** `1.0.0`. The public API is stable: see
> [Versioning](#versioning). No device driver has been tried on a real device yet:
> try a sale, a refund and a daily close on yours before relying on it.

## Requirements

- Swift 6.3 toolchain
- iOS 17 or macOS 14
- Xcode 27 or a compatible Swift 6.3 installation

The package has no remote dependencies.

## Versioning

From 1.0.0 the package follows [Semantic Versioning](https://semver.org): a
minor release does not break code that uses the public API, with two exceptions.

- Public enums may gain cases in a minor release: new failures, statuses and
  payment outcomes. Keep a `default` branch in a `switch` over them. The
  changelog lists every new case.
- `*Testing` products may change in a minor release. They exist for tests and
  previews only.

A device driver says in its documentation whether it has been tried on a real
device. Fixing what a driver sends to a device is a patch, not a breaking change.

## Installation

Add the package in Xcode, or declare only the products your module needs:

```swift
dependencies: [
    .package(
        url: "https://github.com/samuelesegrini/easymanager-pos.git",
        from: "1.0.0"
    ),
],
targets: [
    .target(
        name: "RestaurantApp",
        dependencies: [
            .product(name: "EMOrderTaking", package: "easymanager-pos"),
            .product(name: "EMOrderTakingUI", package: "easymanager-pos"),
        ]
    ),
]
```

For local development, point at a checkout whose folder is named
`easymanager-pos`, so the package identity still matches:
`.package(path: "../easymanager-pos")`.

## Product model

Each feature is split by responsibility. Engines point only inward; optional
presentation, device adapters, and test support point toward the engine.

| Family | Public products |
| --- | --- |
| Foundations | `EMEssentials`, `EMMoney` |
| Devices and fiscal | `EMHardwareKit`, `EMFiscalIT`, `EMEpsonEPOS`, `EMRCHPrintF`, `EMCustomRT`, `EMXonXoff`, `EMESCPOS`, `EMECR17` |
| Feature engines | `EMFloorPlan`, `EMOrderTaking`, `EMKitchenDisplay`, `EMInventory`, `EMLoyalty`, `EMReservations`, `EMCheckout` |
| SwiftUI | `EMDesignSystem` and the matching `*UI` products |
| Hardware adapters | `EMOrderTakingHardware`, `EMCheckoutFiscalIT` |
| Test support | `EMHardwareKitTesting`, `EMFiscalITTesting`, and the matching `*Testing` products |

A headless engine never imports SwiftUI, the design system, Supabase, EMCore, or
raw country/vendor hardware APIs. It owns its domain values, failures, and small
external protocols. Applications provide persistence and composition at their
boundary.

For example, Checkout accepts `CheckoutPaymentAuthorizing` and
`CheckoutFiscalIssuing`. An Italian installation can opt into
`EMCheckoutFiscalIT` to route those operations through `HardwareHub`; another
consumer can provide different adapters without pulling Italian fiscal types
into its checkout logic.

## Small example

```swift
import EMCheckout
import EMMoney

let line = try CheckoutFiscalReceipt.Line(
    description: "Lunch menu",
    quantity: 1,
    unitPrice: Money(cents: 1_250),
    department: 2
)
let receipt = CheckoutFiscalReceipt(
    lines: [line],
    payments: [
        .init(method: .elettronico, amount: Money(cents: 1_250)),
    ]
)
```

See [`Fixtures/Consumers`](Fixtures/Consumers) for ordinary downstream builds
that import every public product without `@testable`.

## Development

```sh
./scripts/check_package_architecture.sh
swift test
swift build -c release
swift build --package-path Fixtures/Consumers
./scripts/docs.sh
```

`./scripts/verify.sh` is the local and CI release gate. Private database and Edge
Function harnesses run only when `EM_IT=1`; they are not required for a public
package release.

## Documentation and support

Run `./scripts/docs.sh` to generate a DocC archive for every public module under
`DerivedData/docc-archives/`. Architecture decisions and the design live in
[`docs`](docs).

- Contributions: [`CONTRIBUTING.md`](CONTRIBUTING.md)
- Security reports: [`SECURITY.md`](SECURITY.md)
- Release history: [`CHANGELOG.md`](CHANGELOG.md)
- License: Apache License 2.0; see [`LICENSE`](LICENSE)
