// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FloorPlanManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "FloorPlanManager", targets: ["FloorPlanManager"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "FloorPlanManager", dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "FloorPlanManagerTests", dependencies: ["FloorPlanManager"]),
    ]
)
