// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMDesignSystem",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMDesignSystem", targets: ["EMDesignSystem"])],
    targets: [
        .target(
            name: "EMDesignSystem",
            resources: [.process("Localizable.xcstrings")]
        ),
        .testTarget(name: "EMDesignSystemTests", dependencies: ["EMDesignSystem"]),
    ]
)
