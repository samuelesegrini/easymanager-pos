public import Foundation

/// La ricetta di un piatto, letta per intero.
public struct RecipeSheet: Sendable, Equatable {
    public let items: [RecipeItem]
    public let products: [ProductStock]
    public let costs: [ProductCost]
    public let dishCost: DishCost?

    public init(
        items: [RecipeItem],
        products: [ProductStock],
        costs: [ProductCost],
        dishCost: DishCost?
    ) {
        self.items = items
        self.products = products
        self.costs = costs
        self.dishCost = dishCost
    }
}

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

package protocol InventoryBackend: Sendable {
    func overview() async throws(EMCoreError) -> InventoryOverview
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
    func recipeSheet(menuItemId: UUID) async throws(EMCoreError) -> RecipeSheet
    func saveRecipeItem(
        menuItemId: UUID,
        productId: UUID,
        quantity: Double
    ) async throws(EMCoreError)
    func deleteRecipeItem(id: UUID) async throws(EMCoreError)
}

/// Inventory overview, product lookup, movements, and recipe administration.
public struct Inventory: Sendable {
    private let backend: any InventoryBackend

    package init(backend: any InventoryBackend) {
        self.backend = backend
    }

    public func overview() async throws(EMCoreError) -> InventoryOverview {
        try await backend.overview()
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



    /// La ricetta di un piatto con tutto ciò che serve a leggerla.
    ///
    /// Righe, prodotti fra cui scegliere, costi unitari e costo del piatto
    /// arrivano insieme: chiesti separatamente mostravano una ricetta con i
    /// costi della volta prima, o un elenco prodotti che non conteneva ancora
    /// quello appena aggiunto.
    public func recipeSheet(menuItemId: UUID) async throws(EMCoreError) -> RecipeSheet {
        try await backend.recipeSheet(menuItemId: menuItemId)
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
}
