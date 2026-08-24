// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "EasyManagerKitConsumers",
    platforms: [.iOS(.v17), .macOS(.v14)],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "EnginesConsumer",
            dependencies: [
                .product(name: "EMEssentials", package: "easymanager"),
                .product(name: "EMMoney", package: "easymanager"),
                .product(name: "EMFloorPlan", package: "easymanager"),
                .product(name: "EMOrderTaking", package: "easymanager"),
                .product(name: "EMKitchenDisplay", package: "easymanager"),
                .product(name: "EMInventory", package: "easymanager"),
                .product(name: "EMLoyalty", package: "easymanager"),
                .product(name: "EMReservations", package: "easymanager"),
                .product(name: "EMCheckout", package: "easymanager"),
            ]
        ),
        .executableTarget(
            name: "AdaptersConsumer",
            dependencies: [
                .product(name: "EMMoney", package: "easymanager"),
                .product(name: "EMHardwareKit", package: "easymanager"),
                .product(name: "EMFiscalIT", package: "easymanager"),
                .product(name: "EMEpsonEPOS", package: "easymanager"),
                .product(name: "EMOrderTakingHardware", package: "easymanager"),
                .product(name: "EMCheckoutFiscalIT", package: "easymanager"),
            ]
        ),
        .executableTarget(
            name: "PresentationConsumer",
            dependencies: [
                .product(name: "EMDesignSystem", package: "easymanager"),
                .product(name: "EMFloorPlanUI", package: "easymanager"),
                .product(name: "EMOrderTakingUI", package: "easymanager"),
                .product(name: "EMKitchenDisplayUI", package: "easymanager"),
                .product(name: "EMInventoryUI", package: "easymanager"),
                .product(name: "EMLoyaltyUI", package: "easymanager"),
                .product(name: "EMReservationsUI", package: "easymanager"),
                .product(name: "EMCheckoutUI", package: "easymanager"),
            ]
        ),
        .executableTarget(
            name: "TestingConsumer",
            dependencies: [
                .product(name: "EMHardwareKitTesting", package: "easymanager"),
                .product(name: "EMFiscalITTesting", package: "easymanager"),
                .product(name: "EMFloorPlanTesting", package: "easymanager"),
                .product(name: "EMOrderTakingTesting", package: "easymanager"),
                .product(name: "EMKitchenDisplayTesting", package: "easymanager"),
                .product(name: "EMInventoryTesting", package: "easymanager"),
                .product(name: "EMLoyaltyTesting", package: "easymanager"),
                .product(name: "EMReservationsTesting", package: "easymanager"),
                .product(name: "EMCheckoutTesting", package: "easymanager"),
            ]
        ),
    ]
)
