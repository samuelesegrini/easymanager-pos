// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "EasyManagerKitConsumers",
    platforms: [.iOS(.v17), .macOS(.v14)],
    dependencies: [
        .package(name: "easymanager-pos", path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "EnginesConsumer",
            dependencies: [
                .product(name: "EMEssentials", package: "easymanager-pos"),
                .product(name: "EMMoney", package: "easymanager-pos"),
                .product(name: "EMFloorPlan", package: "easymanager-pos"),
                .product(name: "EMOrderTaking", package: "easymanager-pos"),
                .product(name: "EMKitchenDisplay", package: "easymanager-pos"),
                .product(name: "EMInventory", package: "easymanager-pos"),
                .product(name: "EMLoyalty", package: "easymanager-pos"),
                .product(name: "EMReservations", package: "easymanager-pos"),
                .product(name: "EMCheckout", package: "easymanager-pos"),
            ]
        ),
        .executableTarget(
            name: "AdaptersConsumer",
            dependencies: [
                .product(name: "EMMoney", package: "easymanager-pos"),
                .product(name: "EMHardwareKit", package: "easymanager-pos"),
                .product(name: "EMFiscalIT", package: "easymanager-pos"),
                .product(name: "EMEpsonEPOS", package: "easymanager-pos"),
                .product(name: "EMRCHPrintF", package: "easymanager-pos"),
                .product(name: "EMCustomRT", package: "easymanager-pos"),
                .product(name: "EMXonXoff", package: "easymanager-pos"),
                .product(name: "EMESCPOS", package: "easymanager-pos"),
                .product(name: "EMECR17", package: "easymanager-pos"),
                .product(name: "EMOrderTakingHardware", package: "easymanager-pos"),
                .product(name: "EMCheckoutFiscalIT", package: "easymanager-pos"),
            ]
        ),
        .executableTarget(
            name: "PresentationConsumer",
            dependencies: [
                .product(name: "EMDesignSystem", package: "easymanager-pos"),
                .product(name: "EMFloorPlanUI", package: "easymanager-pos"),
                .product(name: "EMOrderTakingUI", package: "easymanager-pos"),
                .product(name: "EMKitchenDisplayUI", package: "easymanager-pos"),
                .product(name: "EMInventoryUI", package: "easymanager-pos"),
                .product(name: "EMLoyaltyUI", package: "easymanager-pos"),
                .product(name: "EMReservationsUI", package: "easymanager-pos"),
                .product(name: "EMCheckoutUI", package: "easymanager-pos"),
            ]
        ),
        .executableTarget(
            name: "TestingConsumer",
            dependencies: [
                .product(name: "EMHardwareKitTesting", package: "easymanager-pos"),
                .product(name: "EMFiscalITTesting", package: "easymanager-pos"),
                .product(name: "EMFloorPlanTesting", package: "easymanager-pos"),
                .product(name: "EMOrderTakingTesting", package: "easymanager-pos"),
                .product(name: "EMKitchenDisplayTesting", package: "easymanager-pos"),
                .product(name: "EMInventoryTesting", package: "easymanager-pos"),
                .product(name: "EMLoyaltyTesting", package: "easymanager-pos"),
                .product(name: "EMReservationsTesting", package: "easymanager-pos"),
                .product(name: "EMCheckoutTesting", package: "easymanager-pos"),
            ]
        ),
    ]
)
