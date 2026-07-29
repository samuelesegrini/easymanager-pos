// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMTheFork",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMTheFork", targets: ["EMTheFork"])],
    dependencies: [.package(path: "../EMIntegrationsKit")],
    targets: [
        .target(name: "EMTheFork", dependencies: ["EMIntegrationsKit"]),
        .testTarget(name: "EMTheForkTests", dependencies: ["EMTheFork"], resources: [.process("Fixtures")]),
    ]
)
