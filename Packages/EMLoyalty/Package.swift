// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMLoyalty",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMLoyalty", targets: ["EMLoyalty"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMMoney"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMLoyalty",
                dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMMoney", "EMDesignSystem"]),
        .testTarget(
            name: "EMLoyaltyTests",
            dependencies: [
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
                "EMLoyalty",
                .product(name: "EMCoreTesting", package: "EMCore"),
            ]
        ),
    ]
)
