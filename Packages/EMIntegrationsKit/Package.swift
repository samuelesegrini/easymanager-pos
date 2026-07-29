// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMIntegrationsKit",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMIntegrationsKit", targets: ["EMIntegrationsKit"])],
    targets: [
        .target(name: "EMIntegrationsKit"),
        .testTarget(name: "EMIntegrationsKitTests", dependencies: ["EMIntegrationsKit"]),
    ]
)
