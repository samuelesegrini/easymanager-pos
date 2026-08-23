import Testing
import Foundation
import EMCoreDomain
import EMInventoryManager
import EMInventoryManagerTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
@Suite("Doppio del magazzino")
struct InMemoryInventoryStoreTests {
    @Test("Un prodotto creato si registra con unità e scorta minima")
    func aCreatedProductIsRecorded() async throws {
        let store = InMemoryInventoryStore()

        _ = try await store.data.createProduct(
            barcode: "800", name: "Farina", unit: "kg", minStock: 5
        )

        let creati = await store.creati
        #expect(creati.count == 1)
        #expect(creati.first?.name == "Farina")
        #expect(creati.first?.minStock == 5)
    }

    @Test("Un movimento si registra con verso e quantità")
    func aMovementIsRecordedWithItsDirection() async throws {
        let store = InMemoryInventoryStore()
        let prodotto = UUID()

        _ = try await store.data.recordMovement(
            productId: prodotto, quantity: 12, lot: nil, expiry: nil,
            kind: .carico, staffId: nil, unitCostCents: 150
        )

        let movimenti = await store.movimenti
        #expect(movimenti.count == 1)
        #expect(movimenti.first?.quantity == 12)
        #expect(movimenti.first?.kind == .carico)
    }

    @Test("Un codice a barre sconosciuto non è un errore: non c'è e basta")
    func anUnknownBarcodeIsNotAnError() async throws {
        let store = InMemoryInventoryStore()

        #expect(try await store.data.productBy(barcode: "mai-visto") == nil)
    }

    @Test("Lo stato di errore si disegna senza staccare un cavo")
    func theFailureStateNeedsNoUnpluggedCable() async {
        let store = InMemoryInventoryStore(failure: .unavailable("timeout"))

        await #expect(throws: InventoryDataFailure.self) {
            try await store.data.overview()
        }
    }
}
