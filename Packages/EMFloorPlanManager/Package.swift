// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMFloorPlanManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMFloorPlanManager", targets: ["EMFloorPlanManager"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMFloorPlanManager", dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "EMFloorPlanManagerTests", dependencies: ["EMFloorPlanManager"]),
    ]
)
