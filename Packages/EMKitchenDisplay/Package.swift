// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMKitchenDisplay",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMKitchenDisplay", targets: ["EMKitchenDisplay"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMKitchenDisplay",
                dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "EMKitchenDisplayTests", dependencies: ["EMKitchenDisplay"]),
    ]
)
