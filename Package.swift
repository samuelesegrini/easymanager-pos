// swift-tools-version: 6.3
import PackageDescription

let productionSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .strictMemorySafety(),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let testSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "EasyManagerKit",
    defaultLocalization: "it",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "EMEssentials", targets: ["EMEssentials"]),
        .library(name: "EMMoney", targets: ["EMMoney"]),
        .library(name: "EMHardwareKit", targets: ["EMHardwareKit"]),
        .library(name: "EMHardwareKitTesting", targets: ["EMHardwareKitTesting"]),
        .library(name: "EMFiscalIT", targets: ["EMFiscalIT"]),
        .library(name: "EMFiscalITTesting", targets: ["EMFiscalITTesting"]),
        .library(name: "EMEpsonEPOS", targets: ["EMEpsonEPOS"]),
        .library(name: "EMRCHPrintF", targets: ["EMRCHPrintF"]),
        .library(name: "EMCustomRT", targets: ["EMCustomRT"]),
        .library(name: "EMXonXoff", targets: ["EMXonXoff"]),
        .library(name: "EMESCPOS", targets: ["EMESCPOS"]),
        .library(name: "EMECR17", targets: ["EMECR17"]),
        .library(name: "EMDesignSystem", targets: ["EMDesignSystem"]),

        .library(name: "EMFloorPlan", targets: ["EMFloorPlan"]),
        .library(name: "EMFloorPlanUI", targets: ["EMFloorPlanUI"]),
        .library(name: "EMFloorPlanTesting", targets: ["EMFloorPlanTesting"]),
        .library(name: "EMOrderTaking", targets: ["EMOrderTaking"]),
        .library(name: "EMOrderTakingUI", targets: ["EMOrderTakingUI"]),
        .library(name: "EMOrderTakingHardware", targets: ["EMOrderTakingHardware"]),
        .library(name: "EMOrderTakingTesting", targets: ["EMOrderTakingTesting"]),
        .library(name: "EMKitchenDisplay", targets: ["EMKitchenDisplay"]),
        .library(name: "EMKitchenDisplayUI", targets: ["EMKitchenDisplayUI"]),
        .library(name: "EMKitchenDisplayTesting", targets: ["EMKitchenDisplayTesting"]),
        .library(name: "EMInventory", targets: ["EMInventory"]),
        .library(name: "EMInventoryUI", targets: ["EMInventoryUI"]),
        .library(name: "EMInventoryTesting", targets: ["EMInventoryTesting"]),
        .library(name: "EMLoyalty", targets: ["EMLoyalty"]),
        .library(name: "EMLoyaltyUI", targets: ["EMLoyaltyUI"]),
        .library(name: "EMLoyaltyTesting", targets: ["EMLoyaltyTesting"]),
        .library(name: "EMReservations", targets: ["EMReservations"]),
        .library(name: "EMReservationsUI", targets: ["EMReservationsUI"]),
        .library(name: "EMReservationsTesting", targets: ["EMReservationsTesting"]),
        .library(name: "EMCheckout", targets: ["EMCheckout"]),
        .library(name: "EMCheckoutUI", targets: ["EMCheckoutUI"]),
        .library(name: "EMCheckoutFiscalIT", targets: ["EMCheckoutFiscalIT"]),
        .library(name: "EMCheckoutTesting", targets: ["EMCheckoutTesting"]),
    ],
    traits: [
        .trait(
            name: "FiscalDiagnostics",
            description: "Adds fiscal receipt inspection interfaces for diagnostics builds."
        ),
    ],
    targets: [
        .target(name: "EMEssentials", path: "Sources/EMEssentials", swiftSettings: productionSettings),
        .target(
            name: "EMMoney", path: "Packages/EMMoney/Sources/EMMoney",
            exclude: ["EMMoney.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMHardwareKit", dependencies: ["EMMoney"],
            path: "Packages/EMHardwareKit/Sources/EMHardwareKit",
            exclude: ["EMHardwareKit.docc"],
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMHardwareKitTesting", dependencies: ["EMHardwareKit", "EMMoney"],
            path: "Packages/EMHardwareKit/Sources/EMHardwareKitTesting", swiftSettings: productionSettings
        ),
        .target(
            name: "EMFiscalIT", dependencies: ["EMMoney", "EMHardwareKit"],
            path: "Packages/EMFiscalIT/Sources/EMFiscalIT",
            exclude: ["EMFiscalIT.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMFiscalITTesting", dependencies: ["EMFiscalIT", "EMHardwareKitTesting"],
            path: "Packages/EMFiscalIT/Sources/EMFiscalITTesting", swiftSettings: productionSettings
        ),
        .target(
            name: "EMEpsonEPOS", dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            path: "Packages/EMEpsonEPOS/Sources/EMEpsonEPOS",
            exclude: ["EMEpsonEPOS.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMRCHPrintF", dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            path: "Packages/EMRCHPrintF/Sources/EMRCHPrintF",
            exclude: ["EMRCHPrintF.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMCustomRT", dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            path: "Packages/EMCustomRT/Sources/EMCustomRT",
            exclude: ["EMCustomRT.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMXonXoff", dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            path: "Packages/EMXonXoff/Sources/EMXonXoff",
            exclude: ["EMXonXoff.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMESCPOS", dependencies: ["EMHardwareKit"],
            path: "Packages/EMESCPOS/Sources/EMESCPOS",
            exclude: ["EMESCPOS.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMECR17", dependencies: ["EMHardwareKit", "EMMoney"],
            path: "Packages/EMECR17/Sources/EMECR17",
            exclude: ["EMECR17.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMDesignSystem", dependencies: ["EMMoney"],
            path: "Packages/EMDesignSystem/Sources/EMDesignSystem",
            exclude: ["EMDesignSystem.docc"],
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),

        .target(
            name: "EMFloorPlan", dependencies: ["EMEssentials"],
            path: "Packages/EMFloorPlan/Sources/EMFloorPlan",
            exclude: ["EMFloorPlan.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMFloorPlanUI", dependencies: ["EMFloorPlan", "EMFloorPlanTesting", "EMDesignSystem"],
            path: "Packages/EMFloorPlan/Sources/EMFloorPlanUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMFloorPlanTesting", dependencies: ["EMFloorPlan"],
            path: "Packages/EMFloorPlan/Sources/EMFloorPlanTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMOrderTaking", dependencies: ["EMEssentials", "EMMoney"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTaking",
            exclude: ["EMOrderTaking.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMOrderTakingUI", dependencies: ["EMOrderTaking", "EMOrderTakingTesting", "EMMoney", "EMDesignSystem"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTakingUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMOrderTakingHardware", dependencies: ["EMOrderTaking", "EMHardwareKit"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTakingHardware", swiftSettings: productionSettings
        ),
        .target(
            name: "EMOrderTakingTesting", dependencies: ["EMOrderTaking"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTakingTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMKitchenDisplay", dependencies: ["EMEssentials"],
            path: "Packages/EMKitchenDisplay/Sources/EMKitchenDisplay", swiftSettings: productionSettings
        ),
        .target(
            name: "EMKitchenDisplayUI", dependencies: ["EMKitchenDisplay", "EMKitchenDisplayTesting", "EMDesignSystem"],
            path: "Packages/EMKitchenDisplay/Sources/EMKitchenDisplayUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMKitchenDisplayTesting", dependencies: ["EMKitchenDisplay"],
            path: "Packages/EMKitchenDisplay/Sources/EMKitchenDisplayTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMInventory", dependencies: ["EMEssentials"],
            path: "Packages/EMInventory/Sources/EMInventory", swiftSettings: productionSettings
        ),
        .target(
            name: "EMInventoryUI", dependencies: ["EMInventory", "EMDesignSystem", "EMHardwareKit", "EMMoney"],
            path: "Packages/EMInventory/Sources/EMInventoryUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMInventoryTesting", dependencies: ["EMInventory"],
            path: "Packages/EMInventory/Sources/EMInventoryTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMLoyalty", dependencies: ["EMEssentials", "EMMoney"],
            path: "Packages/EMLoyalty/Sources/EMLoyalty", swiftSettings: productionSettings
        ),
        .target(
            name: "EMLoyaltyUI", dependencies: ["EMLoyalty", "EMLoyaltyTesting", "EMDesignSystem", "EMHardwareKit", "EMMoney"],
            path: "Packages/EMLoyalty/Sources/EMLoyaltyUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMLoyaltyTesting", dependencies: ["EMLoyalty"],
            path: "Packages/EMLoyalty/Sources/EMLoyaltyTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMReservations", dependencies: ["EMEssentials"],
            path: "Packages/EMReservations/Sources/EMReservations", swiftSettings: productionSettings
        ),
        .target(
            name: "EMReservationsUI", dependencies: ["EMReservations", "EMReservationsTesting", "EMDesignSystem"],
            path: "Packages/EMReservations/Sources/EMReservationsUI",
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMReservationsTesting", dependencies: ["EMReservations"],
            path: "Packages/EMReservations/Sources/EMReservationsTesting", swiftSettings: productionSettings
        ),

        .target(
            name: "EMCheckout",
            dependencies: ["EMEssentials", "EMOrderTaking", "EMLoyalty", "EMMoney"],
            path: "Packages/EMCheckout/Sources/EMCheckout",
            exclude: ["EMCheckout.docc"], swiftSettings: productionSettings
        ),
        .target(
            name: "EMCheckoutUI", dependencies: ["EMCheckout", "EMLoyalty", "EMMoney", "EMDesignSystem"],
            path: "Packages/EMCheckout/Sources/EMCheckoutUI",
            exclude: ["EMCheckoutUI.docc"],
            resources: [.process("Localizable.xcstrings")], swiftSettings: productionSettings
        ),
        .target(
            name: "EMCheckoutFiscalIT", dependencies: ["EMCheckout", "EMMoney", "EMHardwareKit", "EMFiscalIT"],
            path: "Packages/EMCheckout/Sources/EMCheckoutFiscalIT", swiftSettings: productionSettings
        ),
        .target(
            name: "EMCheckoutTesting", dependencies: ["EMCheckout", "EMOrderTaking", "EMLoyalty", "EMMoney"],
            path: "Packages/EMCheckout/Sources/EMCheckoutTesting", swiftSettings: productionSettings
        ),

        .testTarget(name: "EMEssentialsTests", dependencies: ["EMEssentials"], path: "Tests/EMEssentialsTests", swiftSettings: testSettings),
        .testTarget(name: "EMMoneyTests", dependencies: ["EMMoney"], path: "Packages/EMMoney/Tests/EMMoneyTests", swiftSettings: testSettings),
        .testTarget(name: "EMHardwareKitTests", dependencies: ["EMHardwareKit", "EMHardwareKitTesting"], path: "Packages/EMHardwareKit/Tests/EMHardwareKitTests", swiftSettings: testSettings),
        .testTarget(name: "EMFiscalITTests", dependencies: ["EMFiscalIT", "EMFiscalITTesting"], path: "Packages/EMFiscalIT/Tests/EMFiscalITTests", swiftSettings: testSettings),
        .testTarget(name: "EMEpsonEPOSTests", dependencies: ["EMEpsonEPOS"], path: "Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests", swiftSettings: testSettings),
        .testTarget(name: "EMRCHPrintFTests", dependencies: ["EMRCHPrintF", "EMFiscalIT", "EMHardwareKit", "EMMoney"], path: "Packages/EMRCHPrintF/Tests/EMRCHPrintFTests", swiftSettings: testSettings),
        .testTarget(name: "EMCustomRTTests", dependencies: ["EMCustomRT", "EMFiscalIT", "EMHardwareKit", "EMMoney"], path: "Packages/EMCustomRT/Tests/EMCustomRTTests", swiftSettings: testSettings),
        .testTarget(name: "EMXonXoffTests", dependencies: ["EMXonXoff", "EMFiscalIT", "EMHardwareKit", "EMHardwareKitTesting", "EMMoney"], path: "Packages/EMXonXoff/Tests/EMXonXoffTests", swiftSettings: testSettings),
        .testTarget(name: "EMESCPOSTests", dependencies: ["EMESCPOS", "EMHardwareKit", "EMHardwareKitTesting"], path: "Packages/EMESCPOS/Tests/EMESCPOSTests", swiftSettings: testSettings),
        .testTarget(name: "EMECR17Tests", dependencies: ["EMECR17", "EMHardwareKit", "EMMoney"], path: "Packages/EMECR17/Tests/EMECR17Tests", swiftSettings: testSettings),
        .testTarget(name: "EMDesignSystemTests", dependencies: ["EMDesignSystem"], path: "Packages/EMDesignSystem/Tests/EMDesignSystemTests", swiftSettings: testSettings),
        .testTarget(
            name: "EMFloorPlanTests", dependencies: ["EMFloorPlan", "EMFloorPlanUI", "EMFloorPlanTesting"],
            path: "Packages/EMFloorPlan/Tests/EMFloorPlanTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMOrderTakingTests", dependencies: ["EMOrderTaking", "EMOrderTakingUI", "EMOrderTakingTesting", "EMHardwareKit"],
            path: "Packages/EMOrderTaking/Tests/EMOrderTakingTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMOrderTakingHardwareTests",
            dependencies: ["EMOrderTaking", "EMOrderTakingHardware", "EMHardwareKit", "EMHardwareKitTesting"],
            path: "Packages/EMOrderTaking/Tests/EMOrderTakingHardwareTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMKitchenDisplayTests", dependencies: ["EMKitchenDisplay", "EMKitchenDisplayUI", "EMKitchenDisplayTesting"],
            path: "Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMInventoryTests", dependencies: ["EMInventory", "EMInventoryUI", "EMInventoryTesting"],
            path: "Packages/EMInventory/Tests/EMInventoryTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMLoyaltyTests", dependencies: ["EMLoyalty", "EMLoyaltyUI", "EMLoyaltyTesting"],
            path: "Packages/EMLoyalty/Tests/EMLoyaltyTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMReservationsTests", dependencies: ["EMReservations", "EMReservationsUI", "EMReservationsTesting"],
            path: "Packages/EMReservations/Tests/EMReservationsTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMCheckoutTests",
            dependencies: ["EMCheckout", "EMCheckoutUI", "EMCheckoutTesting", "EMOrderTaking", "EMLoyalty", "EMMoney", "EMHardwareKit", "EMDesignSystem"],
            path: "Packages/EMCheckout/Tests/EMCheckoutTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMCheckoutFiscalITTests",
            dependencies: ["EMCheckout", "EMCheckoutFiscalIT", "EMHardwareKit", "EMHardwareKitTesting", "EMFiscalIT", "EMFiscalITTesting", "EMMoney"],
            path: "Packages/EMCheckout/Tests/EMCheckoutFiscalITTests", swiftSettings: testSettings
        ),
        .testTarget(
            name: "PackageArchitectureTests",
            dependencies: ["EMMoney", "EMFloorPlan", "EMInventory", "EMKitchenDisplay", "EMLoyalty", "EMOrderTaking", "EMReservations"],
            path: "Tests/Architecture", swiftSettings: testSettings
        ),
    ]
)
