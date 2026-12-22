import EMLoyalty
import EMLoyaltyTesting
@testable import EMLoyaltyUI
import Foundation
import Testing

/// Esportare e cancellare i dati di un cliente, guidati come fa la scheda.
@MainActor
@Suite("Dati personali di un cliente")
struct PersonalDataTests {
    private let giulia = CustomerPoints(customerId: UUID(), name: "Giulia", cardCode: "T-1", punti: 12)
    private let luca = CustomerPoints(customerId: UUID(), name: "Luca", punti: 3)

    private func store() -> InMemoryLoyaltyStore {
        InMemoryLoyaltyStore(
            overview: LoyaltyOverview(customers: [giulia, luca], openBalances: [], settings: .standard),
            customers: [giulia, luca], cards: ["T-1": giulia.id]
        )
    }

    @Test("Cancellato, sparisce dall'elenco e la sua tessera non si riconosce più")
    func erasing() async {
        let store = store()
        let model = LoyaltyModel(data: await store.data)
        await model.load()
        await model.lookup(card: "T-1")
        #expect(model.scanned?.id == giulia.id)

        #expect(await model.erase(giulia))

        #expect(model.customers.map(\.name) == ["Luca"])
        #expect(model.scanned == nil)
        await model.lookup(card: "T-1")
        #expect(model.cardNotFound)
        #expect(await store.erasedCustomers == [giulia.id])
    }

    @Test("Se il server rifiuta, il cliente resta e si legge perché")
    func refusedErasure() async {
        let store = store()
        let model = LoyaltyModel(data: await store.data)
        await model.load()
        await store.fail(with: .backend("EMDEB"))

        #expect(await model.erase(giulia) == false)

        #expect(model.customers.count == 2)
        #expect(model.lastError?.contains("saldare") == true)
    }

    @Test("L'esportazione restituisce il testo da consegnare")
    func exporting() async {
        let store = store()
        let model = LoyaltyModel(data: await store.data)
        #expect(await model.export(giulia)?.contains("Giulia") == true)
        #expect(await store.exportedCustomers == [giulia.id])
    }

    @Test("Ogni rifiuto dice che cosa fare, senza codici")
    func readableRefusals() {
        let failures: [LoyaltyDataFailure] = [
            .backend("EMDEB"), .backend("EMPRE"), .rejected("forbidden"), .rejected("23503"),
            .mutationMayHaveCommitted(nil), .unavailable("timeout"), .unauthenticated,
        ]
        let sentences = failures.map(LoyaltyModel.readable)
        #expect(Set(sentences).count == failures.count)
        for sentence in sentences + [LoyaltyModel.readable(.backend("XX000"))] {
            #expect(!sentence.contains("EM"))
            #expect(!sentence.contains("0"))
        }
    }

    @Test("Chi integra da prima non deve cambiare niente")
    func existingConformances() async {
        struct Older: LoyaltyData {
            func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview { throw .cancelled }
            func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings { .standard }
            func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(LoyaltyDataFailure) {}
            func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints? { nil }
            func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints? { nil }
            func createCustomer(
                name: String, contact: String?, cardCode: String?
            ) async throws(LoyaltyDataFailure) -> UUID { UUID() }
            func redeem(customerID: UUID, points: Int) async throws(LoyaltyDataFailure) -> Int { 0 }
        }
        await #expect(throws: LoyaltyDataFailure.rejected("unsupported")) {
            try await Older().eraseCustomer(id: UUID())
        }
    }
}
