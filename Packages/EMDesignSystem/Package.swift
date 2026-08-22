// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMDesignSystem",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMDesignSystem", targets: ["EMDesignSystem"])],
    // L'unica dipendenza del design system, e vale la deroga: `EMMoney` è una
    // struct sopra Foundation e aritmetica intera. `EMMoneyText` prendeva
    // `cents: Int` proprio per non dipendere da niente, e il prezzo era che ogni
    // chiamante spacchettava un `Money` in un `Int` e da lì in poi il compilatore
    // smetteva di guardare.
    dependencies: [.package(path: "../EMMoney")],
    targets: [
        .target(
            name: "EMDesignSystem",
            dependencies: ["EMMoney"],
            resources: [.process("Localizable.xcstrings")]
        ),
        .testTarget(name: "EMDesignSystemTests", dependencies: ["EMDesignSystem"]),
    ]
)
