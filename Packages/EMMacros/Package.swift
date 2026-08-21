// swift-tools-version: 6.2
import PackageDescription
import CompilerPluginSupport

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.2")),
    .treatAllWarnings(as: .error),
]

// Le macro del progetto. Vive in un pacchetto suo perché un plugin di
// compilazione ha una struttura diversa da una libreria: il codice che gira
// *durante* la build (`.macro`) e quello che finisce nel binario (`.target`)
// non possono stare nello stesso target.
let package = Package(
    name: "EMMacros",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMMacros", targets: ["EMMacros"])],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", from: "600.0.0")
    ],
    targets: [
        .macro(
            name: "EMMacrosPlugin",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMMacros",
            dependencies: ["EMMacrosPlugin"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMMacrosTests",
            dependencies: [
                "EMMacrosPlugin",
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax"),
            ],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
