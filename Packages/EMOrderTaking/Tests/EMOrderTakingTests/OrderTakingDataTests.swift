import Foundation
import Testing
import EMCoreDomain
@testable import EMOrderTaking

private struct AlternateCatalog: OrderCatalogData {
    let value: OrderCatalogSnapshot

    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        value
    }

    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        [listID: 125]
    }

}

private func loadCatalog(from data: any OrderCatalogData) async throws -> OrderCatalogSnapshot {
    try await data.snapshot()
}

@Test func catalogSeamAcceptsAnAlternateDatabaseAdapter() async throws {
    let category = MenuCategory(id: UUID(), name: "Pizze", sort: 0)
    let item = MenuItem(
        id: UUID(), categoryId: category.id, name: "Margherita", priceCents: 800,
        vatRate: 10, department: "pizzeria", variants: [], allergens: [],
        soldOut: false, sort: 0
    )
    let expected = OrderCatalogSnapshot(
        categories: [category],
        items: [item],
        devices: [],
        priceLists: [],
        comboGroups: [],
        comboOptions: []
    )

    let loaded = try await loadCatalog(from: AlternateCatalog(value: expected))

    #expect(loaded == expected)
}

@Test func dataFailuresExposeStableDiagnosticCodes() {
    #expect(OrderTakingDataFailure.unavailable.diagnosticCode == "unavailable")
    #expect(OrderTakingDataFailure.mutationMayHaveCommitted.diagnosticCode == "mutation-may-have-committed")
    #expect(OrderTakingDataFailure.rejected(code: "price-list").diagnosticCode == "price-list")
}

@Test func sessionMutationTranslationPreservesOutcomeUncertainty() {
    #expect(
        EMCoreError.cancelled(.mayHaveCommitted).orderTakingDataFailure
            == .mutationMayHaveCommitted
    )
    #expect(
        EMCoreError.connectivity(ConnectivityFailure(disposition: .mayHaveCommitted))
            .orderTakingDataFailure == .mutationMayHaveCommitted
    )
}
