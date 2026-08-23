// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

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
        .target(
            name: "EMOrderTaking",
            dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMDesignSystem", "EMHardwareKit", "EMMoney"],
            resources: [
                .process("Localizable.xcstrings"),
                .copy("EMOrderTaking.docc"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMOrderTakingTests",
            dependencies: [
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),"EMOrderTaking"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
