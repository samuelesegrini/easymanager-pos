// swift-tools-version: 6.2
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .defaultIsolation(MainActor.self),
    .strictMemorySafety(),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMCheckout",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMCheckout", targets: ["EMCheckout"])],
    traits: [
        .trait(
            name: "FiscalDiagnostics",
            description: "Adds fiscal receipt inspection APIs for package consumers and diagnostics builds."
        ),
        .trait(
            name: "MockHardware",
            description: "Adds deterministic fiscal register, POS, and barcode-source test doubles."
        ),
        .trait(
            name: "PreviewSupport",
            description: "Adds deterministic checkout fixtures and a SwiftUI demo screen for previews and docs.",
            enabledTraits: ["MockHardware"]
        ),
    ],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(
            name: "EMCheckout",
            dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCheckoutTests",
            dependencies: ["EMCheckout"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
