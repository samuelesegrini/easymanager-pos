// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FloorPlanManager",
    platforms: [.iOS(.v17), .macOS(.v14)],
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
