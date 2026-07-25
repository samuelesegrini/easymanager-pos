// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMHardwareKit",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMHardwareKit", targets: ["EMHardwareKit"])],
    targets: [
        .target(name: "EMHardwareKit"),
        .testTarget(name: "EMHardwareKitTests", dependencies: ["EMHardwareKit"]),
    ]
)
