import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite(.enabled(if: integrationEnabled), .serialized)
struct InventoryRepositoryIntegrationTests {
    func loggedAdmin() async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func caricoRaisesGiacenzaAndBarcodeLookupWorks() async throws {
        let repo = Inventory(client: try await loggedAdmin())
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
        let after = try #require(try await repo.overview().stock.first { $0.id == id })
        #expect(after.giacenza == 3)
    }

    @Test func unknownBarcodeReturnsNil() async throws {
        let repo = Inventory(client: try await loggedAdmin())
        #expect(try await repo.productBy(barcode: "0000000000000") == nil)
    }

    @Test func shoppingListHasProductsUnderThreshold() async throws {
        let repo = Inventory(client: try await loggedAdmin())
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

        let list = try await repo.overview().shopping
        let mancante = try #require(list.first { $0.id == sotto })
        #expect(mancante.manca == 5)                  // giacenza 0, soglia 5
        #expect(!list.contains { $0.id == sopra })    // 10 > 1: non serve comprarlo
    }

    /// Un lotto con scadenza compare, e con il **residuo**.
    ///
    /// Il test si crea le proprie condizioni invece di appoggiarsi alla farina
    /// del seed, ed è cambiato per una ragione precisa: dalla migrazione `00028`
    /// `expiring_lots` mostra solo i lotti che ci sono ancora, e la farina del
    /// seed si consuma a ogni comanda di Margherita che un'altra suite invia.
    /// L'asserzione passava finché il residuo era positivo e sarebbe diventata
    /// rossa da sola, un giorno, senza che nulla fosse rotto.
    @Test func expiringLotsCarryTheirDate() async throws {
        let repo = Inventory(client: try await loggedAdmin())
        let prodotto = try await repo.createProduct(
            barcode: "TEST-SCAD-\(UUID().uuidString.prefix(8))",
            name: "Scadenza Test", unit: "kg", minStock: 0)
        let scadenza = Date().addingTimeInterval(20 * 24 * 3600)
        _ = try await repo.recordMovement(productId: prodotto, quantity: 10, lot: "L1",
                                          expiry: scadenza, kind: .carico, staffId: nil)

        let lotto = try #require(try await repo.overview().expiring.first { $0.productId == prodotto })
        #expect(lotto.quantity == 10)
        #expect(lotto.lot == "L1")
    }

    /// Il difetto che la `00028` chiude: prima il lotto restava in elenco con la
    /// quantità **caricata**, per sempre. Dieci chili finiti da tre mesi
    /// risultavano ancora dieci chili in scadenza, e una schermata di alert di
    /// cui non ci si fida è peggio che non averla.
    @Test func aConsumedLotLeavesTheExpiryList() async throws {
        let repo = Inventory(client: try await loggedAdmin())
        let prodotto = try await repo.createProduct(
            barcode: "TEST-FINITO-\(UUID().uuidString.prefix(8))",
            name: "Finito Test", unit: "kg", minStock: 0)
        _ = try await repo.recordMovement(productId: prodotto, quantity: 4, lot: nil,
                                          expiry: Date().addingTimeInterval(86400),
                                          kind: .carico, staffId: nil)
        _ = try await repo.recordMovement(productId: prodotto, quantity: -4, lot: nil,
                                          expiry: nil, kind: .scarico, staffId: nil)

        #expect(!(try await repo.overview().expiring).contains { $0.productId == prodotto })
    }
}
