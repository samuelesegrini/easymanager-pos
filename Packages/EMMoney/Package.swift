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

// Il pavimento è basso di proposito, ed è l'unico pacchetto del repository in
// cui lo è: qui dentro c'è Foundation e aritmetica intera. Pretendere iOS 27 da
// un tipo che non usa niente di iOS 27 è un pavimento che nessuna riga di
// codice giustifica — e questo è il pacchetto con più probabilità di servire a
// qualcuno che non è questa app.
let package = Package(
    name: "EMMoney",
    defaultLocalization: "it",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMMoney", targets: ["EMMoney"])],
    targets: [
        .target(name: "EMMoney", exclude: ["EMMoney.docc"], swiftSettings: strictSwiftSettings),
        .testTarget(name: "EMMoneyTests", dependencies: ["EMMoney"], swiftSettings: testSwiftSettings),
    ]
)
