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
    products: [
        .library(name: "EMHardwareKit", targets: ["EMHardwareKit"]),
        // I doppi deterministici sono un **prodotto**, non un trait. Chi non li
        // dichiara nelle proprie dipendenze non se li ritrova nel binario.
        .library(name: "EMHardwareKitTesting", targets: ["EMHardwareKitTesting"]),
    ],
    dependencies: [.package(path: "../EMMoney")],
    targets: [
        .target(
            name: "EMHardwareKit",
            dependencies: ["EMMoney"],
            exclude: ["EMHardwareKit.docc"],
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: strictSwiftSettings
        ),
        .target(
            name: "EMHardwareKitTesting",
            dependencies: ["EMHardwareKit", "EMMoney"],
            swiftSettings: strictSwiftSettings
        ),
        .testTarget(
            name: "EMHardwareKitTests",
            dependencies: ["EMHardwareKit", "EMHardwareKitTesting"],
            swiftSettings: testSwiftSettings
        ),
    ]
)
