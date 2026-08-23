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
                dependencies: ["EMCore", "EMHardwareKit", "EMMoney", "EMDesignSystem"]),
        .testTarget(
            name: "EMLoyaltyTests",
            dependencies: [
                "EMLoyalty",
                .product(name: "EMCoreTesting", package: "EMCore"),
            ]
        ),
    ]
)
