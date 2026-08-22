// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMCore",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMCore", targets: ["EMCore"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "EMCore",
            dependencies: [
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            // Il catalogo .docc NON va escluso: escluderlo lo toglie dal target, e
            // DocC pubblica solo il dump dei simboli — niente articoli, niente
            // pagina principale. E i link rotti smettono di segnalarsi, perche'
            // nessuno li risolve piu'.
            resources: [
                .process("Localizable.xcstrings"),
                .copy("EMCore.docc"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCoreTests",
            dependencies: ["EMCore"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCoreIntegrationTests",
            dependencies: [
                "EMCore",
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCorePublicInterfaceTests",
            dependencies: ["EMCore"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
