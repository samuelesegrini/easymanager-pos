// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMInventoryManager",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMInventoryManager", targets: ["EMInventoryManager"]),
        // I doppi sono un prodotto: chi li vuole li linka, e la libreria che
        // si pubblica non se li porta dietro.
        .library(name: "EMInventoryManagerTesting", targets: ["EMInventoryManagerTesting"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMInventoryManager",
                dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMDesignSystem"]),
        .target(
            name: "EMInventoryManagerTesting",
            dependencies: [
                "EMInventoryManager",
                .product(name: "EMCoreDomain", package: "EMCore"),
            ]
        ),
        .testTarget(
            name: "EMInventoryManagerTests",
            dependencies: [
                "EMInventoryManagerTesting",
                "EMInventoryManager",
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
            ]
        ),
    ]
)
