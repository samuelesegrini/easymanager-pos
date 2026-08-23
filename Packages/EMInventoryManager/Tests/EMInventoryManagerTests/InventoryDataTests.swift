import Foundation
import Testing
import EMCoreDomain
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

/// L'adapter su EMCore è il punto in cui il vocabolario cambia proprietario:
/// se lasciasse passare un ``EMCoreError``, il magazzino dovrebbe conoscere il
/// vocabolario di un pacchetto che non è il suo.
@Suite("EMCoreInventoryData: traduzione dei fallimenti")
struct EMCoreInventoryDataFailureTests {
    private let data = EMCoreInventoryData(inventory: EMCoreClient.unavailable.inventory)

    @Test("Un backend irraggiungibile diventa .unavailable, non un errore EMCore")
    func unreachableBackendBecomesFeatureVocabulary() async {
        do {
            _ = try await data.overview()
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == .unavailable("unavailable"))
            #expect(error.mutationDisposition == .notSent)
        }
    }

    @Test("Una scrittura non partita non chiede riconciliazione")
    func notSentMutationIsNotUncertain() async {
        do {
            _ = try await data.createProduct(
                barcode: nil, name: "Farina", unit: "kg", minStock: 0
            )
            Issue.record("la scrittura doveva fallire")
        } catch {
            #expect(error.mutationDisposition == .notSent)
        }
    }
}
