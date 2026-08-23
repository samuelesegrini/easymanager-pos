// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMReservations",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMReservations", targets: ["EMReservations"]),
        // I doppi sono un prodotto: chi li vuole li linka, e la libreria che
        // si pubblica non se li porta dietro.
        .library(name: "EMReservationsTesting", targets: ["EMReservationsTesting"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "EMReservations", dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMDesignSystem"]),
        .target(
            name: "EMReservationsTesting",
            dependencies: [
                "EMReservations",
                .product(name: "EMCoreDomain", package: "EMCore"),
            ]
        ),
        .testTarget(
            name: "EMReservationsTests",
            dependencies: [
                "EMReservationsTesting",
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
                "EMReservations",
                .product(name: "EMCoreTesting", package: "EMCore"),
            ]
        ),
    ]
)
