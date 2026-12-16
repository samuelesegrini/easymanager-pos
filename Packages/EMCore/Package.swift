// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMCore",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        // Il vocabolario di dominio, senza il driver. Il widget e le superfici
        // dell'app che non costruiscono il client prendono solo questo: senza,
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
            // Nessuna dipendenza, ed e' il punto. Dalla 0.1 di EasyManagerKit i
            // pacchetti di funzionalita' non lo importano piu': l'app traduce
            // questo vocabolario nel loro, in App/Adapters.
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
