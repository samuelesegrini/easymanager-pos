// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMReservations",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMReservations", targets: ["EMReservations"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMReservations", dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(
            name: "EMReservationsTests",
            dependencies: [
                "EMReservations",
                .product(name: "EMCoreTesting", package: "EMCore"),
            ]
        ),
    ]
)
