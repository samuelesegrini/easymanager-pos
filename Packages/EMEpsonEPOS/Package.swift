// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMEpsonEPOS",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMEpsonEPOS", targets: ["EMEpsonEPOS"])],
    dependencies: [.package(path: "../EMHardwareKit")],
    targets: [
        .target(name: "EMEpsonEPOS", dependencies: ["EMHardwareKit"]),
        .testTarget(name: "EMEpsonEPOSTests", dependencies: ["EMEpsonEPOS"]),
    ]
)
