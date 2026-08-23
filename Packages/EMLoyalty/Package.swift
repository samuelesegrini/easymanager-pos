// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMLoyalty",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMLoyalty", targets: ["EMLoyalty"]),
        // I doppi sono un prodotto: chi li vuole li linka, e la libreria che
        // si pubblica non se li porta dietro.
        .library(name: "EMLoyaltyTesting", targets: ["EMLoyaltyTesting"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMMoney"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMLoyalty",
                dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMMoney", "EMDesignSystem"]),
        .target(
            name: "EMLoyaltyTesting",
            dependencies: [
                "EMLoyalty",
                .product(name: "EMCoreDomain", package: "EMCore"),
            ]
        ),
        .testTarget(
            name: "EMLoyaltyTests",
            dependencies: [
                "EMLoyaltyTesting",
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
                "EMLoyalty",
                .product(name: "EMCoreTesting", package: "EMCore"),
            ]
        ),
    ]
)
