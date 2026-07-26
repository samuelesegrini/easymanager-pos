// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InventoryManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "InventoryManager", targets: ["InventoryManager"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "InventoryManager",
                dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "InventoryManagerTests", dependencies: ["InventoryManager"]),
    ]
)
