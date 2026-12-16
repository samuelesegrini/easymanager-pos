import Foundation
import EMCoreDomain
import EMInventory

/// Il magazzino di EMCore visto dal pacchetto del magazzino.
struct EMCoreInventoryData: InventoryData {
    let inventory: Inventory

    func overview() async throws(InventoryDataFailure) -> EMInventory.InventoryOverview {
        try await InventoryDataFailure.translating {
            EMInventory.InventoryOverview(try await inventory.overview())
        }
    }

    func productBy(barcode: String) async throws(InventoryDataFailure) -> EMInventory.ProductStock? {
        try await InventoryDataFailure.translating {
            try await inventory.productBy(barcode: barcode).map(EMInventory.ProductStock.init)
        }
    }

    func createProduct(
        barcode: String?, name: String, unit: String, minStock: Double
    ) async throws(InventoryDataFailure) -> UUID {
        try await InventoryDataFailure.translating {
            try await inventory.createProduct(
                barcode: barcode, name: name, unit: unit, minStock: minStock
            )
        }
    }

    func recordMovement(
        productId: UUID, quantity: Double, lot: String?, expiry: Date?,
        kind: EMInventory.MovementKind, staffId: UUID?, unitCostCents: Int?
    ) async throws(InventoryDataFailure) -> UUID {
        try await InventoryDataFailure.translating {
            try await inventory.recordMovement(
                productId: productId, quantity: quantity, lot: lot,
                expiry: expiry, kind: EMCoreDomain.MovementKind(kind),
                staffId: staffId, unitCostCents: unitCostCents
            )
        }
    }
}

extension InventoryDataFailure: EMCorePersistenceFailure {}

extension EMInventory.InventoryOverview {
    /// EMCore non porta i costi piatto nella panoramica: li legge la scheda
    /// ricetta, una voce alla volta. Restano vuoti come prima della 0.1.
    init(_ value: EMCoreDomain.InventoryOverview) {
        self.init(
            stock: value.stock.map(EMInventory.ProductStock.init),
            expiring: value.expiring.map(EMInventory.ExpiringLot.init),
            shopping: value.shopping.map(EMInventory.ShoppingItem.init),
            costs: value.costs.map(EMInventory.ProductCost.init)
        )
    }
}

extension EMInventory.DishCost {
    init(_ value: EMCoreDomain.DishCost) {
        self.init(
            menuItemId: value.menuItemId,
            name: value.name,
            priceCents: value.priceCents,
            ingredienti: value.ingredienti,
            ingredientiConPrezzo: value.ingredientiConPrezzo,
            costoCents: value.costoCents
        )
    }
}

extension EMInventory.ExpiringLot {
    init(_ value: EMCoreDomain.ExpiringLot) {
        self.init(
            id: value.id,
            productId: value.productId,
            name: value.name,
            quantity: value.quantity,
            lot: value.lot,
            expiry: value.expiry
        )
    }
}

extension EMInventory.MovementKind {
    init(_ value: EMCoreDomain.MovementKind) {
        switch value {
        case .carico: self = .carico
        case .scarico: self = .scarico
        case .rettifica: self = .rettifica
        }
    }
}

extension EMCoreDomain.MovementKind {
    init(_ value: EMInventory.MovementKind) {
        switch value {
        case .carico: self = .carico
        case .scarico: self = .scarico
        case .rettifica: self = .rettifica
        }
    }
}

extension EMInventory.ProductCost {
    init(_ value: EMCoreDomain.ProductCost) {
        self.init(
            productId: value.productId,
            name: value.name,
            giacenza: value.giacenza,
            valoreCents: value.valoreCents,
            costoUnitarioCents: value.costoUnitarioCents
        )
    }
}

extension EMInventory.ProductStock {
    init(_ value: EMCoreDomain.ProductStock) {
        self.init(
            productId: value.productId,
            name: value.name,
            barcode: value.barcode,
            unit: value.unit,
            minStock: value.minStock,
            giacenza: value.giacenza
        )
    }
}

extension EMInventory.RecipeItem {
    init(_ value: EMCoreDomain.RecipeItem) {
        self.init(
            id: value.id,
            menuItemId: value.menuItemId,
            productId: value.productId,
            quantity: value.quantity
        )
    }
}

extension EMInventory.ShoppingItem {
    init(_ value: EMCoreDomain.ShoppingItem) {
        self.init(
            productId: value.productId,
            name: value.name,
            unit: value.unit,
            minStock: value.minStock,
            giacenza: value.giacenza
        )
    }
}

