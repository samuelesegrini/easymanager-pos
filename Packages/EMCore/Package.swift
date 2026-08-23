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
    products: [
        // Il vocabolario di dominio, senza il driver. I pacchetti che
        // consumano EMCore non nominano mai `EMCoreClient`: gli servono `Order`,
        // `MenuItem`, i moduli di dominio e `EMCoreError`. Prendendo `EMCore`
        // si portavano dietro supabase-swift e i suoi sei pin transitivi per
        // codice che non chiamano.
        .library(name: "EMCoreDomain", targets: ["EMCoreDomain"]),
        .library(name: "EMCore", targets: ["EMCore"]),
        // I doppi sono un prodotto, come in EMHardwareKit, EMFiscalIT e
        // EMCheckout: chi li vuole li linka, e la libreria che si pubblica non
        // se li porta dietro.
        .library(name: "EMCoreTesting", targets: ["EMCoreTesting"]),
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "EMCoreDomain",
            // Nessuna dipendenza, ed e' il punto: e' il pavimento su cui stanno
            // i sette pacchetti di funzionalita'.
            resources: [
                .process("Localizable.xcstrings"),
                .copy("EMCoreDomain.docc"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMCore",
            dependencies: [
                "EMCoreDomain",
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            // Il catalogo .docc NON va escluso: escluderlo lo toglie dal target, e
            // DocC pubblica solo il dump dei simboli — niente articoli, niente
            // pagina principale. E i link rotti smettono di segnalarsi, perche'
            // nessuno li risolve piu'.
            resources: [
                .copy("EMCore.docc"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMCoreTesting",
            dependencies: ["EMCore", "EMCoreDomain"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCoreTests",
            dependencies: ["EMCore", "EMCoreDomain"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCoreIntegrationTests",
            dependencies: [
                "EMCore",
                "EMCoreDomain",
                .product(name: "Supabase", package: "supabase-swift"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCorePublicInterfaceTests",
            dependencies: ["EMCore", "EMCoreDomain"],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
