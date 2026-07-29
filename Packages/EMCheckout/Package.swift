// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMCheckout",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMCheckout", targets: ["EMCheckout"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMCheckout", dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "EMCheckoutTests", dependencies: ["EMCheckout"]),
    ]
)
