// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMHardwareKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMHardwareKit", targets: ["EMHardwareKit"])],
    targets: [
        .target(name: "EMHardwareKit"),
        .testTarget(name: "EMHardwareKitTests", dependencies: ["EMHardwareKit"]),
    ]
)
