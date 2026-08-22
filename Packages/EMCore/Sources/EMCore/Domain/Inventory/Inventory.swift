public import Foundation

public struct InventoryOverview: Sendable, Equatable {
    public let stock: [ProductStock]
    public let expiring: [ExpiringLot]
    public let shopping: [ShoppingItem]
    public let costs: [ProductCost]

    public init(
        stock: [ProductStock],
        expiring: [ExpiringLot],
        shopping: [ShoppingItem],
        costs: [ProductCost]
    ) {
        self.stock = stock
        self.expiring = expiring
        self.shopping = shopping
        self.costs = costs
    }
}

protocol InventoryBackend: Sendable {
    func overview() async throws(EMCoreError) -> InventoryOverview
    func stock() async throws(EMCoreError) -> [ProductStock]
    func productBy(barcode: String) async throws(EMCoreError) -> ProductStock?
    func createProduct(
        barcode: String?,
        name: String,
        unit: String,
        minStock: Double
    ) async throws(EMCoreError) -> UUID
    func recordMovement(
        productId: UUID,
        quantity: Double,
        lot: String?,
        expiry: Date?,
        kind: MovementKind,
        staffId: UUID?,
        unitCostCents: Int?
    ) async throws(EMCoreError) -> UUID
    func costs() async throws(EMCoreError) -> [ProductCost]
    func dishCosts() async throws(EMCoreError) -> [DishCost]
    func recipe(menuItemId: UUID) async throws(EMCoreError) -> [RecipeItem]
    func saveRecipeItem(
        menuItemId: UUID,
        productId: UUID,
        quantity: Double
    ) async throws(EMCoreError)
    func deleteRecipeItem(id: UUID) async throws(EMCoreError)
    func expiring() async throws(EMCoreError) -> [ExpiringLot]
    func shoppingList() async throws(EMCoreError) -> [ShoppingItem]
}

/// Inventory overview, product lookup, movements, and recipe administration.
public struct Inventory: Sendable {
    private let backend: any InventoryBackend

    init(backend: any InventoryBackend) {
        self.backend = backend
    }

    public func overview() async throws(EMCoreError) -> InventoryOverview {
        try await backend.overview()
    }

    public func stock() async throws(EMCoreError) -> [ProductStock] {
        try await backend.stock()
    }

    public func productBy(barcode: String) async throws(EMCoreError) -> ProductStock? {
        try await backend.productBy(barcode: barcode)
    }

    @discardableResult
    public func createProduct(
        barcode: String?,
        name: String,
        unit: String,
        minStock: Double
    ) async throws(EMCoreError) -> UUID {
        try await backend.createProduct(
            barcode: barcode,
            name: name,
            unit: unit,
            minStock: minStock
        )
    }

    @discardableResult
    public func recordMovement(
        productId: UUID,
        quantity: Double,
        lot: String?,
        expiry: Date?,
        kind: MovementKind,
        staffId: UUID?,
        unitCostCents: Int? = nil
    ) async throws(EMCoreError) -> UUID {
        try await backend.recordMovement(
            productId: productId,
            quantity: quantity,
            lot: lot,
            expiry: expiry,
            kind: kind,
            staffId: staffId,
            unitCostCents: unitCostCents
        )
    }

    public func costs() async throws(EMCoreError) -> [ProductCost] {
        try await backend.costs()
    }

    public func dishCosts() async throws(EMCoreError) -> [DishCost] {
        try await backend.dishCosts()
    }

    public func recipe(menuItemId: UUID) async throws(EMCoreError) -> [RecipeItem] {
        try await backend.recipe(menuItemId: menuItemId)
    }

    public func saveRecipeItem(
        menuItemId: UUID,
        productId: UUID,
        quantity: Double
    ) async throws(EMCoreError) {
        try await backend.saveRecipeItem(
            menuItemId: menuItemId,
            productId: productId,
            quantity: quantity
        )
    }

    public func deleteRecipeItem(id: UUID) async throws(EMCoreError) {
        try await backend.deleteRecipeItem(id: id)
    }

    public func expiring() async throws(EMCoreError) -> [ExpiringLot] {
        try await backend.expiring()
    }

    public func shoppingList() async throws(EMCoreError) -> [ShoppingItem] {
        try await backend.shoppingList()
    }
}
