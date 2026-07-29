// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMGoogleReserve",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMGoogleReserve", targets: ["EMGoogleReserve"])],
    dependencies: [.package(path: "../EMIntegrationsKit")],
    targets: [
        .target(name: "EMGoogleReserve", dependencies: ["EMIntegrationsKit"]),
        .testTarget(name: "EMGoogleReserveTests", dependencies: ["EMGoogleReserve"], resources: [.process("Fixtures")]),
    ]
)
