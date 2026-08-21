// swift-tools-version: 6.3
import PackageDescription

let strictSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

// I test tengono tutto tranne `strictMemorySafety`.
//
// La macro `#Playground` espande codice che chiama `Playgrounds.__store`, e
// quella chiamata usa costrutti unsafe non marcati: l'errore nasce dentro
// l'espansione, quindi non è correggibile da chi scrive il playground. La
// garanzia serve sul codice che viene spedito, e i test non lo sono.
let testSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EMHardwareKit",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMHardwareKit", targets: ["EMHardwareKit"])],
    traits: [
        .trait(
            name: "HardwareDiagnostics",
            description: "Adds structured hardware diagnostic snapshots for admin surfaces and support builds."
        ),
        .trait(
            name: "MockHardware",
            description: "Adds deterministic print, fiscal, payment, and scanner test doubles."
        ),
        .trait(
            name: "PreviewSupport",
            description: "Adds deterministic hardware fixtures for previews and documentation.",
            enabledTraits: ["MockHardware", "HardwareDiagnostics"]
        ),
    ],
    targets: [
        .target(
            name: "EMHardwareKit",
            exclude: ["EMHardwareKit.docc"],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMHardwareKitTests",
            dependencies: ["EMHardwareKit"],
            swiftSettings: testSwiftSettings
        ),
    ]
)
