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
    ],
    targets: [
        .target(name: "EMOrderTaking",
                dependencies: ["EMCore", "EMDesignSystem", "EMHardwareKit"]),
        .testTarget(name: "EMOrderTakingTests", dependencies: ["EMOrderTaking"]),
    ]
)
