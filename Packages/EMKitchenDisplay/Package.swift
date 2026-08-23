// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMKitchenDisplay",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMKitchenDisplay", targets: ["EMKitchenDisplay"])],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(
            name: "EMKitchenDisplay",
            dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMDesignSystem"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMKitchenDisplayTests",
            dependencies: [
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),"EMKitchenDisplay"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
