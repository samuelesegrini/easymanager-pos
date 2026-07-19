// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EMCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "EMCore", targets: ["EMCore"])],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.0.0")
    ],
    targets: [
        .target(name: "EMCore", dependencies: [.product(name: "Supabase", package: "supabase-swift")]),
        .testTarget(name: "EMCoreTests", dependencies: ["EMCore"]),
    ]
)
