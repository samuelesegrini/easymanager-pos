// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMEpsonEPOS",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMEpsonEPOS", targets: ["EMEpsonEPOS"])],
    dependencies: [
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMFiscalIT"),
        .package(path: "../EMMoney"),
    ],
    targets: [
        .target(
            name: "EMEpsonEPOS",
            dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMEpsonEPOSTests",
            dependencies: ["EMEpsonEPOS"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
