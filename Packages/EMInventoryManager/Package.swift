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
                dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMDesignSystem"]),
        .testTarget(
            name: "EMInventoryManagerTests",
            dependencies: [
                "EMInventoryManager",
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
            ]
        ),
    ]
)
