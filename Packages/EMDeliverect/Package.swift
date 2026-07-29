// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMDeliverect",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMDeliverect", targets: ["EMDeliverect"])],
    dependencies: [.package(path: "../EMIntegrationsKit")],
    targets: [
        .target(name: "EMDeliverect", dependencies: ["EMIntegrationsKit"]),
        .testTarget(name: "EMDeliverectTests", dependencies: ["EMDeliverect"],
                    resources: [.process("Fixtures")]),
    ]
)
