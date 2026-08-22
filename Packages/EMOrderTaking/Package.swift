// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMOrderTaking",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMOrderTaking", targets: ["EMOrderTaking"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMMoney"),
    ],
    targets: [
        .target(name: "EMOrderTaking",
                dependencies: ["EMCore", "EMDesignSystem", "EMHardwareKit", "EMMoney"]),
        .testTarget(name: "EMOrderTakingTests", dependencies: ["EMOrderTaking"]),
    ]
)
