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
        let farina = try #require(try await repo.productBy(barcode: "8001234567890"))
        #expect(farina.name == "Farina")
        #expect(farina.unit == "kg")
        let before = farina.giacenza

        _ = try await repo.recordMovement(productId: farina.id, quantity: 3, lot: "L1",
                                          expiry: nil, kind: .carico, staffId: nil)
        let after = try #require(try await repo.stock().first { $0.id == farina.id })
        #expect(after.giacenza == before + 3)

        // Rimette la giacenza com'era: il test non lascia scorie sul seed.
        _ = try await repo.recordMovement(productId: farina.id, quantity: -3, lot: nil,
                                          expiry: nil, kind: .rettifica, staffId: nil)
    }

    @Test func unknownBarcodeReturnsNil() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        #expect(try await repo.productBy(barcode: "0000000000000") == nil)
    }

    @Test func shoppingListHasProductsUnderThreshold() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        let list = try await repo.shoppingList()
        // Pomodoro: nessun carico di seed -> giacenza 0, soglia 3 -> in lista.
        let pomodoro = try #require(list.first { $0.name == "Pomodoro" })
        #expect(pomodoro.manca == 3)
        // Farina: carico di seed 10 > soglia 5 -> non in lista.
        #expect(!list.contains { $0.name == "Farina" })
    }

    @Test func expiringLotsCarryTheirDate() async throws {
        let repo = InventoryRepository(client: try await loggedAdmin())
        // Il carico di seed della farina ha una scadenza a +20 giorni.
        let lots = try await repo.expiring()
        #expect(lots.contains { $0.name == "Farina" })
    }
}
