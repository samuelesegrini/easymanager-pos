import Foundation
import Testing
import EMCore
@testable import EMInventoryManager

private struct AlternateInventoryData: InventoryData {
    let value: InventoryOverview

    func overview() async throws(InventoryDataFailure) -> InventoryOverview { value }
    func productBy(barcode: String) async throws(InventoryDataFailure) -> ProductStock? { nil }
    func createProduct(
        barcode: String?, name: String, unit: String, minStock: Double
    ) async throws(InventoryDataFailure) -> UUID { UUID() }
    func recordMovement(
        productId: UUID, quantity: Double, lot: String?, expiry: Date?,
        kind: MovementKind, staffId: UUID?, unitCostCents: Int?
    ) async throws(InventoryDataFailure) -> UUID { UUID() }
}

@MainActor @Test func inventoryLoadsOneOverviewFromAlternateAdapter() async {
    let overview = InventoryOverview(stock: [], expiring: [], shopping: [], costs: [])
    let model = InventoryModel(data: AlternateInventoryData(value: overview), staffID: nil)

    await model.load()

    #expect(model.stock == overview.stock)
    #expect(model.expiring == overview.expiring)
    #expect(model.shopping == overview.shopping)
    #expect(model.costs == overview.costs)
}
