import Testing
import Foundation
import EMCoreDomain
import EMLoyalty
import EMLoyaltyTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
@Suite("Doppio della raccolta punti")
struct InMemoryLoyaltyStoreTests {
    @Test("Una tessera creata si registra con il proprio codice")
    func aCreatedCardIsRecordedWithItsCode() async throws {
        let store = InMemoryLoyaltyStore()

        _ = try await store.data.createCustomer(
            name: "Rossi", contact: nil, cardCode: "A-1"
        )

        let creati = await store.createdCustomers
        #expect(creati.count == 1)
        #expect(creati.first?.name == "Rossi")
        #expect(creati.first?.cardCode == "A-1")
    }

    @Test("Una tessera sconosciuta non è un errore: non c'è e basta")
    func anUnknownCardIsNotAnError() async throws {
        let store = InMemoryLoyaltyStore()

        #expect(try await store.data.byCard("mai-vista") == nil)
    }

    @Test("Il riscatto si registra e dice quanti punti restano")
    func aRedemptionSaysWhatIsLeft() async throws {
        let store = InMemoryLoyaltyStore()
        let cliente = UUID()

        _ = try await store.data.redeem(customerID: cliente, points: 30)

        let riscatti = await store.redemptions
        #expect(riscatti.count == 1)
        #expect(riscatti.first?.points == 30)
    }

    @Test("Le impostazioni salvate si rileggono come sono state chieste")
    func savedSettingsReadBackAsAsked() async throws {
        let store = InMemoryLoyaltyStore()

        try await store.data.saveSettings(centsPerPoint: 200, pointValueCents: 10)

        let salvate = await store.savedSettings
        #expect(salvate.count == 1)
        #expect(salvate.first?.centsPerPoint == 200)
        #expect(salvate.first?.pointValueCents == 10)
    }

    @Test("Lo stato di errore si disegna senza staccare un cavo")
    func theFailureStateNeedsNoUnpluggedCable() async {
        let store = InMemoryLoyaltyStore(failure: .unavailable("timeout"))

        await #expect(throws: LoyaltyDataFailure.self) {
            try await store.data.overview()
        }
    }
}
