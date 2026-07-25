// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OrderTaking",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "OrderTaking", targets: ["OrderTaking"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
        .package(path: "../EMHardwareKit"),
    ],
    targets: [
        .target(name: "OrderTaking",
                dependencies: ["EMCore", "EMDesignSystem", "EMHardwareKit"]),
        .testTarget(name: "OrderTakingTests", dependencies: ["OrderTaking"]),
    ]
)
