import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

let checkoutIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

/// Una RT finta: registra i documenti battuti e assegna numeri progressivi.
final class FakeFiscalRegister: FiscalRegister, @unchecked Sendable {
    private(set) var receipts: [FiscalReceipt] = []
    func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
        receipts.append(r); return FiscalOutcome(documentNumber: "DOC-\(receipts.count)")
    }
    func dailyClose() async throws {}
    func checkHealth() async throws {}
}

@Suite(.enabled(if: checkoutIntegrationEnabled), .serialized)
@MainActor
struct CheckoutModelIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        return client
    }

    @Test func attachedCustomerAccruesPointsAndRedeemsAsDiscount() async throws {
        let client = try await loggedCassa()
        let loyalty = LoyaltyRepository(client: client)
        let cliente = try #require(try await loyalty.byCard("TESSERA-DEV-1"))
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "3" })
        // Piatto SENZA ricetta di proposito: la Margherita scaricherebbe la farina
        // (scarico automatico del Piano 6) e falserebbe il test del magazzino, che
        // gira in parallelo sullo stesso database.
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Bruschetta" })
        let lines = try await OrderRepository(client: client).submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId

        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: FakeFiscalRegister(), terminal: nil)
        await model.load()
        let attached = await model.attachCard("TESSERA-DEV-1")
        #expect(attached)
        #expect(model.customer?.id == cliente.id)

        // Il riscatto non può mai superare il conto né il saldo.
        #expect(model.redeemablePoints <= model.customer?.punti ?? 0)

        let before = try #require(try await loyalty.byId(cliente.id)).punti
        await model.takeCash(model.outstanding)      // incasso col cliente agganciato
        #expect(model.outstanding == .zero)
        try await model.settle()

        // I punti sono maturati dal trigger sul database, non da una chiamata dell'app.
        let after = try #require(try await loyalty.byId(cliente.id)).punti
        #expect(after > before)
    }

    @Test func settlingLeavesADocumentInTheFiscalRegister() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Bruschetta" })
        let lines = try await OrderRepository(client: client).submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let orderId = try #require(lines.first).orderId

        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: FakeFiscalRegister(), terminal: nil)
        await model.load()
        await model.takeCash(model.outstanding)
        try await model.settle()

        // Il registro sa COSA e' stato emesso, non solo che qualcuno ha pagato.
        let oggi = Date()
        let documenti = try await CheckoutRepository(client: client)
            .fiscalDocuments(from: oggi, to: oggi)
        let mio = try #require(documenti.first { $0.orderId == orderId })
        #expect(mio.kind == .scontrino)
        #expect(mio.totalCents == model.bill.total.cents)
        // La RT finta non dice niente sulla trasmissione: sconosciuto, mai "ok".
        #expect(mio.transmissionStatus == .sconosciuto)
    }

    @Test func settlesWholeBillWithCashAndBatchesOneFiscalReceipt() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D2" })
        // Anche qui un piatto senza ricetta: quale sia è indifferente per lo
        // scontrino, ma la Margherita muoverebbe il magazzino di un'altra suite.
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Bruschetta" })
        let lines = try await OrderRepository(client: client).submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId

        let fake = FakeFiscalRegister()
        let model = CheckoutModel(client: client, orderId: orderId, staffId: nil,
                                  fiscal: fake, terminal: nil)
        await model.load()
        #expect(model.outstanding > .zero)               // c'è da incassare
        await model.takeCash(model.outstanding)          // paga tutto (robusto a righe residue)
        #expect(model.outstanding == .zero)
        try await model.settle()                         // batte lo scontrino, chiude il conto
        #expect(fake.receipts.count == 1)
        #expect(fake.receipts.first?.total == model.bill.total)
        #expect(try await TableRepository(client: client).tableStatus()
            .first { $0.name == "D2" }?.occupied == false)
    }
}
