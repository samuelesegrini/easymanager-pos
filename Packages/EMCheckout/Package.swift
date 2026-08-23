// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    // Il modulo importa SwiftUI a livelli diversi (public nei file con `View`
    // pubbliche, internal negli altri). Senza un default esplicito, l'import
    // implicito che Xcode genera nel "preview thunk" resta ambiguo e la canvas
    // fallisce con "missing preview" per tutto il modulo. Con questa feature
    // l'import implicito vale `internal` in modo deterministico: le preview
    // compilano di nuovo. Tutti gli import del target sono già espliciti, quindi
    // la feature non declassa nulla.
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMCheckout",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "EMCheckout", targets: ["EMCheckout"]),
        // I doppi deterministici sono un prodotto, non un trait: chi integra la
        // cassa li linka esplicitamente, e il target che spedisce non porta
        // dentro `#if` che cambiano cosa esiste.
        .library(name: "EMCheckoutTesting", targets: ["EMCheckoutTesting"]),
    ],
    traits: [
        .trait(
            name: "FiscalDiagnostics",
            description: "Adds fiscal receipt inspection APIs for package consumers and diagnostics builds."
        ),
    ],
    dependencies: [
        .package(path: "../EMCore"),
        .package(path: "../EMHardwareKit"),
        .package(path: "../EMFiscalIT"),
        .package(path: "../EMMoney"),
        .package(path: "../EMDesignSystem"),
    ],
    targets: [
        .target(
            name: "EMCheckout",
            dependencies: [.product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMFiscalIT", "EMMoney", "EMDesignSystem"],
            // Il catalogo .docc NON va escluso: escluderlo lo toglie dal target, e
            // DocC pubblica solo il dump dei simboli — niente articoli, niente
            // tutorial, niente pagina principale. E i link rotti smettono di
            // segnalarsi, perche' nessuno li risolve piu'.
            resources: [
                .process("Localizable.xcstrings"),
                .copy("EMCheckout.docc"),
            ],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMCheckoutTesting",
            dependencies: ["EMCheckout", .product(name: "EMCoreDomain", package: "EMCore"), "EMHardwareKit", "EMFiscalIT", "EMMoney"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMCheckoutTests",
            dependencies: [
                // Il client vive qui, non nella libreria: i doppi lo costruiscono.
                .product(name: "EMCore", package: "EMCore"),
                "EMCheckout", "EMCheckoutTesting", "EMDesignSystem",
                .product(name: "EMHardwareKitTesting", package: "EMHardwareKit"),
                .product(name: "EMFiscalITTesting", package: "EMFiscalIT"),
            ],
            swiftSettings: strictSwiftSettings
        ),
    ]
)
