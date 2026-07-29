import Foundation
import Testing
import EMCore
@testable import EMInventoryManager

let inventoryIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: inventoryIntegrationEnabled), .serialized)
@MainActor
struct InventoryModelIntegrationTests {
    func loggedAdmin() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func scanThenCaricoRaisesGiacenza() async throws {
        let model = InventoryModel(client: try await loggedAdmin(), staffId: nil)
        await model.lookup(barcode: "8001234567890")     // Farina
        let found = try #require(model.scanned)
        let before = found.giacenza

        await model.carico(productId: found.id, quantity: 4, expiry: nil, lot: "L9")
        let after = try #require(model.stock.first { $0.id == found.id })
        #expect(after.giacenza == before + 4)
        #expect(model.lastError == nil)

        // Rimette com'era: la suite non lascia scorie sul seed.
        await model.movimento(productId: found.id, quantity: -4, kind: .rettifica)
        #expect(model.stock.first { $0.id == found.id }?.giacenza == before)
    }

    @Test func unknownBarcodeKeepsTheCodeForCreation() async throws {
        let model = InventoryModel(client: try await loggedAdmin(), staffId: nil)
        await model.lookup(barcode: "0000000000000")
        #expect(model.scanned == nil)                     // non censito
        #expect(model.lastScannedCode == "0000000000000") // ma il codice resta
        #expect(model.lastError == nil)                   // e non è un errore
    }

    @Test func loadFillsShoppingListAndExpiring() async throws {
        let model = InventoryModel(client: try await loggedAdmin(), staffId: nil)
        await model.load()
        #expect(model.shopping.contains { $0.name == "Pomodoro" })  // sotto soglia
        #expect(model.expiring.contains { $0.name == "Farina" })    // lotto con scadenza
    }
}
