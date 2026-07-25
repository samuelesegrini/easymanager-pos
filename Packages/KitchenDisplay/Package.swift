// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KitchenDisplay",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "KitchenDisplay", targets: ["KitchenDisplay"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "KitchenDisplay",
                dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "KitchenDisplayTests", dependencies: ["KitchenDisplay"]),
    ]
)
