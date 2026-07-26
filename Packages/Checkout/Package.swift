// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Checkout",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Checkout", targets: ["Checkout"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "Checkout", dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"]),
    ]
)
