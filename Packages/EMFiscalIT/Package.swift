// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let testSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

// `IT` nel nome non è un vezzo: è un avviso. Qui dentro c'è la fiscalità
// **italiana** — il documento commerciale, il non riscosso, la trasmissione
// telematica all'Agenzia delle Entrate. Chi cerca un RKSV austriaco o un NF525
// francese sta guardando il pacchetto sbagliato, e il nome glielo dice prima che
// scriva una riga.
let package = Package(
    name: "EMFiscalIT",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [
        .library(name: "EMFiscalIT", targets: ["EMFiscalIT"]),
        .library(name: "EMFiscalITTesting", targets: ["EMFiscalITTesting"]),
    ],
    dependencies: [
        .package(path: "../EMMoney"),
        .package(path: "../EMHardwareKit"),
    ],
    targets: [
        .target(
            name: "EMFiscalIT",
            dependencies: ["EMMoney", "EMHardwareKit"],
            exclude: ["EMFiscalIT.docc"],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMFiscalITTesting",
            dependencies: ["EMFiscalIT", "EMMoney", "EMHardwareKit"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMFiscalITTests",
            dependencies: ["EMFiscalIT", "EMFiscalITTesting"],
            swiftSettings: testSwiftSettings
        ),
    ]
)
