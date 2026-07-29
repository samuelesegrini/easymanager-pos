// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Loyalty",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Loyalty", targets: ["Loyalty"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "Loyalty",
                dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "LoyaltyTests", dependencies: ["Loyalty"]),
    ]
)
