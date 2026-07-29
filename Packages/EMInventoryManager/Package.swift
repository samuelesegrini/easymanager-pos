// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMInventoryManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMInventoryManager", targets: ["EMInventoryManager"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMInventoryManager",
                dependencies: ["EMCore", "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(name: "EMInventoryManagerTests", dependencies: ["EMInventoryManager"]),
    ]
)
