// swift-tools-version: 6.3
import PackageDescription

let productionSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .strictMemorySafety(),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

let testSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
    .enableExperimentalFeature("DebugDescriptionMacro"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .treatAllWarnings(as: .error),
]

// Removed target-by-target as the Swift 6.0 feature modules gain explicit
// import access and strict-memory-safe implementations during this migration.
let migrationSettings: [SwiftSetting] = [
    .swiftLanguageMode(.version("6.3")),
]

let package = Package(
    name: "EasyManagerKit",
    defaultLocalization: "it",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "EMEssentials", targets: ["EMEssentials"]),
        .library(name: "EMMoney", targets: ["EMMoney"]),
        .library(name: "EMHardwareKit", targets: ["EMHardwareKit"]),
        .library(name: "EMHardwareKitTesting", targets: ["EMHardwareKitTesting"]),
        .library(name: "EMFiscalIT", targets: ["EMFiscalIT"]),
        .library(name: "EMFiscalITTesting", targets: ["EMFiscalITTesting"]),
        .library(name: "EMEpsonEPOS", targets: ["EMEpsonEPOS"]),
        .library(name: "EMDesignSystem", targets: ["EMDesignSystem"]),
        .library(name: "EMFloorPlanManager", targets: ["EMFloorPlanManager"]),
        .library(name: "EMFloorPlanManagerTesting", targets: ["EMFloorPlanManagerTesting"]),
        .library(name: "EMOrderTaking", targets: ["EMOrderTaking"]),
        .library(name: "EMOrderTakingTesting", targets: ["EMOrderTakingTesting"]),
        .library(name: "EMKitchenDisplay", targets: ["EMKitchenDisplay"]),
        .library(name: "EMKitchenDisplayTesting", targets: ["EMKitchenDisplayTesting"]),
        .library(name: "EMCheckout", targets: ["EMCheckout"]),
        .library(name: "EMCheckoutTesting", targets: ["EMCheckoutTesting"]),
        .library(name: "EMReservations", targets: ["EMReservations"]),
        .library(name: "EMReservationsTesting", targets: ["EMReservationsTesting"]),
        .library(name: "EMLoyalty", targets: ["EMLoyalty"]),
        .library(name: "EMLoyaltyTesting", targets: ["EMLoyaltyTesting"]),
        .library(name: "EMInventoryManager", targets: ["EMInventoryManager"]),
        .library(name: "EMInventoryManagerTesting", targets: ["EMInventoryManagerTesting"]),
    ],
    traits: [
        .trait(
            name: "FiscalDiagnostics",
            description: "Adds fiscal receipt inspection interfaces for diagnostics builds."
        ),
    ],
    targets: [
        .target(
            name: "EMEssentials",
            path: "Sources/EMEssentials",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMCoreDomain",
            path: "Packages/EMCore/Sources/EMCoreDomain",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMMoney",
            path: "Packages/EMMoney/Sources/EMMoney",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMHardwareKit",
            dependencies: ["EMMoney"],
            path: "Packages/EMHardwareKit/Sources/EMHardwareKit",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMHardwareKitTesting",
            dependencies: ["EMHardwareKit", "EMMoney"],
            path: "Packages/EMHardwareKit/Sources/EMHardwareKitTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMFiscalIT",
            dependencies: ["EMMoney", "EMHardwareKit"],
            path: "Packages/EMFiscalIT/Sources/EMFiscalIT",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMFiscalITTesting",
            dependencies: ["EMFiscalIT", "EMMoney", "EMHardwareKit"],
            path: "Packages/EMFiscalIT/Sources/EMFiscalITTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMEpsonEPOS",
            dependencies: ["EMHardwareKit", "EMFiscalIT", "EMMoney"],
            path: "Packages/EMEpsonEPOS/Sources/EMEpsonEPOS",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMDesignSystem",
            dependencies: ["EMMoney"],
            path: "Packages/EMDesignSystem/Sources/EMDesignSystem",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMFloorPlanManager",
            dependencies: ["EMCoreDomain", "EMDesignSystem"],
            path: "Packages/EMFloorPlanManager/Sources/EMFloorPlanManager",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMFloorPlanManagerTesting",
            dependencies: ["EMFloorPlanManager", "EMCoreDomain"],
            path: "Packages/EMFloorPlanManager/Sources/EMFloorPlanManagerTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMOrderTaking",
            dependencies: ["EMCoreDomain", "EMDesignSystem", "EMHardwareKit", "EMMoney"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTaking",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMOrderTakingTesting",
            dependencies: ["EMOrderTaking", "EMCoreDomain"],
            path: "Packages/EMOrderTaking/Sources/EMOrderTakingTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMKitchenDisplay",
            dependencies: ["EMCoreDomain", "EMDesignSystem"],
            path: "Packages/EMKitchenDisplay/Sources/EMKitchenDisplay",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMKitchenDisplayTesting",
            dependencies: ["EMKitchenDisplay", "EMCoreDomain"],
            path: "Packages/EMKitchenDisplay/Sources/EMKitchenDisplayTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMCheckout",
            dependencies: [
                "EMCoreDomain", "EMHardwareKit", "EMFiscalIT", "EMMoney", "EMDesignSystem",
            ],
            path: "Packages/EMCheckout/Sources/EMCheckout",
            resources: [.process("Localizable.xcstrings")],
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMCheckoutTesting",
            dependencies: [
                "EMCheckout", "EMCoreDomain", "EMHardwareKit", "EMFiscalIT", "EMMoney",
            ],
            path: "Packages/EMCheckout/Sources/EMCheckoutTesting",
            swiftSettings: productionSettings
        ),
        .target(
            name: "EMReservations",
            dependencies: ["EMCoreDomain", "EMDesignSystem"],
            path: "Packages/EMReservations/Sources/EMReservations",
            swiftSettings: migrationSettings
        ),
        .target(
            name: "EMReservationsTesting",
            dependencies: ["EMReservations", "EMCoreDomain"],
            path: "Packages/EMReservations/Sources/EMReservationsTesting",
            swiftSettings: migrationSettings
        ),
        .target(
            name: "EMLoyalty",
            dependencies: ["EMCoreDomain", "EMHardwareKit", "EMMoney", "EMDesignSystem"],
            path: "Packages/EMLoyalty/Sources/EMLoyalty",
            swiftSettings: migrationSettings
        ),
        .target(
            name: "EMLoyaltyTesting",
            dependencies: ["EMLoyalty", "EMCoreDomain"],
            path: "Packages/EMLoyalty/Sources/EMLoyaltyTesting",
            swiftSettings: migrationSettings
        ),
        .target(
            name: "EMInventoryManager",
            dependencies: ["EMCoreDomain", "EMHardwareKit", "EMDesignSystem"],
            path: "Packages/EMInventoryManager/Sources/EMInventoryManager",
            swiftSettings: migrationSettings
        ),
        .target(
            name: "EMInventoryManagerTesting",
            dependencies: ["EMInventoryManager", "EMCoreDomain"],
            path: "Packages/EMInventoryManager/Sources/EMInventoryManagerTesting",
            swiftSettings: migrationSettings
        ),
        .testTarget(
            name: "EMEssentialsTests",
            dependencies: ["EMEssentials"],
            path: "Tests/EMEssentialsTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMMoneyTests",
            dependencies: ["EMMoney"],
            path: "Packages/EMMoney/Tests/EMMoneyTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMHardwareKitTests",
            dependencies: ["EMHardwareKit", "EMHardwareKitTesting"],
            path: "Packages/EMHardwareKit/Tests/EMHardwareKitTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMFiscalITTests",
            dependencies: ["EMFiscalIT", "EMFiscalITTesting"],
            path: "Packages/EMFiscalIT/Tests/EMFiscalITTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMEpsonEPOSTests",
            dependencies: ["EMEpsonEPOS"],
            path: "Packages/EMEpsonEPOS/Tests/EMEpsonEPOSTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMDesignSystemTests",
            dependencies: ["EMDesignSystem"],
            path: "Packages/EMDesignSystem/Tests/EMDesignSystemTests",
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMFloorPlanManagerTests",
            dependencies: ["EMFloorPlanManager", "EMFloorPlanManagerTesting", "EMCoreDomain"],
            path: "Packages/EMFloorPlanManager/Tests/EMFloorPlanManagerTests",
            exclude: ["EMCoreFloorPlanDataTests.swift"],
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMOrderTakingTests",
            dependencies: [
                "EMOrderTaking", "EMOrderTakingTesting", "EMCoreDomain", "EMHardwareKitTesting",
            ],
            path: "Packages/EMOrderTaking/Tests/EMOrderTakingTests",
            exclude: ["EMCoreOrderTakingDataTests.swift"],
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMKitchenDisplayTests",
            dependencies: ["EMKitchenDisplay", "EMKitchenDisplayTesting", "EMCoreDomain"],
            path: "Packages/EMKitchenDisplay/Tests/EMKitchenDisplayTests",
            exclude: ["EMCoreKitchenDataTests.swift", "KitchenBoardIntegrationTests.swift"],
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMCheckoutTests",
            dependencies: [
                "EMCheckout", "EMCheckoutTesting", "EMCoreDomain", "EMDesignSystem",
                "EMHardwareKitTesting", "EMFiscalITTesting",
            ],
            path: "Packages/EMCheckout/Tests/EMCheckoutTests",
            exclude: ["CheckoutModelIntegrationTests.swift"],
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "EMReservationsTests",
            dependencies: ["EMReservations", "EMReservationsTesting", "EMCoreDomain"],
            path: "Packages/EMReservations/Tests/EMReservationsTests",
            exclude: ["ReservationsDataTests.swift"],
            swiftSettings: migrationSettings
        ),
        .testTarget(
            name: "EMLoyaltyTests",
            dependencies: ["EMLoyalty", "EMLoyaltyTesting", "EMCoreDomain"],
            path: "Packages/EMLoyalty/Tests/EMLoyaltyTests",
            exclude: ["LoyaltyDataTests.swift"],
            swiftSettings: migrationSettings
        ),
        .testTarget(
            name: "EMInventoryManagerTests",
            dependencies: ["EMInventoryManager", "EMInventoryManagerTesting", "EMCoreDomain"],
            path: "Packages/EMInventoryManager/Tests/EMInventoryManagerTests",
            exclude: ["InventoryDataTests.swift", "InventoryModelIntegrationTests.swift"],
            swiftSettings: migrationSettings
        ),
    ]
)
