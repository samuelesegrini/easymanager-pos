// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMCore",
    defaultLocalization: "it",
    platforms: [.iOS("27.0"), .macOS("27.0")],
    products: [.library(name: "EMCore", targets: ["EMCore"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0"),
        .package(path: "../EMMacros"),
    ],
    targets: [
        .target(name: "EMCore", dependencies: [
            .product(name: "Supabase", package: "supabase-swift"),
            .product(name: "EMMacros", package: "EMMacros"),
        ]),
        .testTarget(name: "EMCoreTests", dependencies: ["EMCore"]),
    ]
)
