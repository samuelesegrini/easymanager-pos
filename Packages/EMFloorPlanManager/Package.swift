// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMFloorPlanManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMFloorPlanManager", targets: ["EMFloorPlanManager"]),
        // I doppi sono un prodotto: chi li vuole li linka, e la libreria che
        // si pubblica non se li porta dietro.
        .library(name: "EMFloorPlanManagerTesting", targets: ["EMFloorPlanManagerTesting"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(
            name: "EMFloorPlanManager",
            dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMDesignSystem"],
            resources: [.copy("EMFloorPlanManager.docc")],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMFloorPlanManagerTesting",
            dependencies: [
                "EMFloorPlanManager",
                .product(name: "EMCoreDomain", package: "EMCore"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMFloorPlanManagerTests",
            dependencies: [
                "EMFloorPlanManagerTesting",
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),"EMFloorPlanManager"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
