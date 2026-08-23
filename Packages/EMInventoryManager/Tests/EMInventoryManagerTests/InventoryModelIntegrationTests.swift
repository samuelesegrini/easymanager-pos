import Foundation
import Testing
import EMCoreDomain
import EMCore
@testable import EMInventoryManager

let inventoryIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: inventoryIntegrationEnabled), .serialized)
@MainActor
struct InventoryModelIntegrationTests {
    func loggedAdmin() async throws -> EMCoreClient {
        let environment = ProcessInfo.processInfo.environment
        let client = try EMCoreClient.live(configuration: EMCoreConfiguration(
            endpoint: URL(string: environment["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321")!,
            publicKey: environment["EM_SUPABASE_ANON_KEY"]
                ?? "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0",
            sessionPersistence: .memory
        ))
        _ = try await client.station.configure(StationCredentials(
            email: "admin@dev.local",
            password: "dev-password"
        ))
        return client
    }

    @Test func scanThenCaricoRaisesGiacenza() async throws {
        let client = try await loggedAdmin()
        let model = InventoryModel(
            data: EMCoreInventoryData(inventory: client.inventory),
            staffID: nil
        )
        // Prodotto creato dal test, con un barcode suo: la farina del seed la
        // muovono anche le comande delle altre suite (scarico automatico per
        // ricetta), e un confronto esatto sulla sua giacenza dipenderebbe da
        // quali test hanno girato prima.
        let barcode = "TEST-SCAN-\(UUID().uuidString.prefix(8))"
        await model.createAndLoad(barcode: barcode, name: "Prodotto Scan Test",
                                  unit: "kg", minStock: 0)
        let found = try #require(model.scanned)
        #expect(found.giacenza == 0)

        await model.carico(productId: found.id, quantity: 4, expiry: nil, lot: "L9")
        let after = try #require(model.stock.first { $0.id == found.id })
        #expect(after.giacenza == 4)
        #expect(model.lastError == nil)

        // E il barcode ritrova il prodotto appena creato.
        await model.lookup(barcode: barcode)
        #expect(model.scanned?.id == found.id)
    }

    @Test func unknownBarcodeKeepsTheCodeForCreation() async throws {
        let client = try await loggedAdmin()
        let model = InventoryModel(
            data: EMCoreInventoryData(inventory: client.inventory),
            staffID: nil
        )
        await model.lookup(barcode: "0000000000000")
        #expect(model.scanned == nil)                     // non censito
        #expect(model.lastScannedCode == "0000000000000") // ma il codice resta
        #expect(model.lastError == nil)                   // e non è un errore
    }

    /// Il modello riempie le tre liste con una lettura sola.
    ///
    /// Le scadenze se le crea il test invece di cercare la farina del seed: da
    /// quando `expiring_lots` mostra il **residuo** (migrazione `00028`), quel
    /// lotto sparisce appena le altre suite hanno consumato abbastanza
    /// Margherite. L'asserzione passava per un residuo positivo e sarebbe
    /// diventata rossa da sola, un giorno, senza che nulla fosse rotto.
    @Test func loadFillsShoppingListAndExpiring() async throws {
        let client = try await loggedAdmin()
        let repo = client.inventory
        let prodotto = try await repo.createProduct(
            barcode: "TEST-MOD-\(UUID().uuidString.prefix(8))",
            name: "Scadenza Modello", unit: "kg", minStock: 0)
        _ = try await repo.recordMovement(productId: prodotto, quantity: 6, lot: nil,
                                          expiry: Date().addingTimeInterval(5 * 86400),
                                          kind: .carico, staffId: nil)

        let model = InventoryModel(
            data: EMCoreInventoryData(inventory: client.inventory),
            staffID: nil
        )
        await model.load()
        #expect(model.shopping.contains { $0.name == "Pomodoro" })  // sotto soglia
        #expect(model.expiring.contains { $0.productId == prodotto })
        // Il costo si carica insieme al resto: e' la lettura che alimenta il
        // valore del magazzino in cima alle giacenze.
        #expect(model.costs.contains { $0.productId == prodotto })
    }
}
