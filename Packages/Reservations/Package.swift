// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Reservations",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "Reservations", targets: ["Reservations"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(name: "Reservations", dependencies: ["EMCore", "EMDesignSystem"]),
        .testTarget(name: "ReservationsTests", dependencies: ["Reservations"]),
    ]
)
