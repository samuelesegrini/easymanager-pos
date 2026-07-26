import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import Checkout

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

    @Test func settlesWholeBillWithCashAndBatchesOneFiscalReceipt() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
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
