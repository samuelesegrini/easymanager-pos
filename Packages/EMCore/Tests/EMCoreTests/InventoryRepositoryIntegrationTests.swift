import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct InventoryRepositoryIntegrationTests {
    func loggedAdmin() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func caricoRaisesGiacenzaAndBarcodeLookupWorks() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        // Prodotto tutto suo, creato al volo: la farina del seed la muovono anche le
        // comande delle altre suite (scarico automatico per ricetta), e un'uguaglianza
        // esatta sulla sua giacenza sarebbe una scommessa sull'ordine dei test.
        let barcode = "TEST-\(UUID().uuidString.prefix(12))"
        let id = try await repo.createProduct(barcode: barcode, name: "Prodotto Test",
                                              unit: "kg", minStock: 0)
        let creato = try #require(try await repo.productBy(barcode: barcode))
        #expect(creato.id == id)
        #expect(creato.giacenza == 0)

        _ = try await repo.recordMovement(productId: id, quantity: 3, lot: "L1",
                                          expiry: nil, kind: .carico, staffId: nil)
        let after = try #require(try await repo.stock().first { $0.id == id })
        #expect(after.giacenza == 3)
    }

    @Test func unknownBarcodeReturnsNil() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        #expect(try await repo.productBy(barcode: "0000000000000") == nil)
    }

    @Test func shoppingListHasProductsUnderThreshold() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        // Due prodotti creati qui: uno sotto soglia, uno sopra. Così la vista si
        // verifica su condizioni note invece che sulla giacenza di seed, che deriva
        // a ogni comanda con ricetta.
        let sotto = try await repo.createProduct(
            barcode: "TEST-LOW-\(UUID().uuidString.prefix(8))",
            name: "Sotto Soglia Test", unit: "kg", minStock: 5)
        let sopra = try await repo.createProduct(
            barcode: "TEST-HIGH-\(UUID().uuidString.prefix(8))",
            name: "Sopra Soglia Test", unit: "kg", minStock: 1)
        _ = try await repo.recordMovement(productId: sopra, quantity: 10, lot: nil,
                                          expiry: nil, kind: .carico, staffId: nil)

        let list = try await repo.shoppingList()
        let mancante = try #require(list.first { $0.id == sotto })
        #expect(mancante.manca == 5)                  // giacenza 0, soglia 5
        #expect(!list.contains { $0.id == sopra })    // 10 > 1: non serve comprarlo
    }

    @Test func expiringLotsCarryTheirDate() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        // Il carico di seed della farina ha una scadenza a +20 giorni.
        let lots = try await repo.expiring()
        #expect(lots.contains { $0.name == "Farina" })
    }
}
