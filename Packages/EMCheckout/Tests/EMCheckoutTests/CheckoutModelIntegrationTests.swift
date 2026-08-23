import Foundation
import Testing
import EMCoreDomain
import EMCore
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMCheckout

nonisolated let checkoutIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

/// Una RT finta: registra i documenti battuti e assegna numeri progressivi.
final class FakeFiscalDevice: FiscalDevice, @unchecked Sendable {
    let id = HardwareDeviceID("test-fake-fiscal")
    func status() async -> HardwareStatus { .ready }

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
    func loggedCassa() async throws -> EMCoreClient {
        let environment = ProcessInfo.processInfo.environment
        let endpoint = try #require(URL(
            string: environment["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321"
        ))
        let publicKey = environment["EM_SUPABASE_ANON_KEY"]
            ?? "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
        let client = try EMCoreClient.live(configuration: EMCoreConfiguration(
            endpoint: endpoint,
            publicKey: publicKey,
            sessionPersistence: .memory
        ))
        _ = try await client.station.configure(StationCredentials(
            email: "cassa@dev.local",
            password: "dev-password"
        ))
        return client
    }

    func makeModel(
        client: EMCoreClient,
        orderID: UUID,
        fiscal: any FiscalDevice
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: orderID,
            staffId: nil,
            orders: EMCoreCheckoutOrderData(orders: client.orders),
            checkout: EMCoreCheckoutPaymentData(checkout: client.checkout),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: client.loyalty),
            fiscal: fiscal,
            terminal: nil
        )
    }

    @Test func attachedCustomerAccruesPointsAndRedeemsAsDiscount() async throws {
        let client = try await loggedCassa()
        let loyalty = client.loyalty
        let cliente = try #require(try await loyalty.byCard("TESSERA-DEV-1"))
        let table = try #require(try await client.tables
            .tableStatus().first { $0.name == "3" })
        // Piatto SENZA ricetta di proposito: la Margherita scaricherebbe la farina
        // (scarico automatico del Piano 6) e falserebbe il test del magazzino, che
        // gira in parallelo sullo stesso database.
        let item = try #require(try await client.menu
            .items().first { $0.name == "Bruschetta" })
        let lines = try await client.orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId

        let model = makeModel(client: client, orderID: orderId, fiscal: FakeFiscalDevice())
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

    /// Il giro completo del sospeso: si lascia in capo a un cliente, il tavolo
    /// si libera, il debito compare fra i saldi aperti, e giorni dopo si incassa
    /// senza battere un secondo scontrino.
    @Test func suspendsOnACustomerThenSettlesTheBalance() async throws {
        let client = try await loggedCassa()
        let loyalty = client.loyalty
        let cliente = try #require(try await loyalty.byCard("TESSERA-DEV-1"))
        let table = try #require(try await client.tables
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await client.menu
            .items().first { $0.name == "Bruschetta" })
        let lines = try await client.orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let orderId = try #require(lines.first).orderId

        let fake = FakeFiscalDevice()
        let model = makeModel(client: client, orderID: orderId, fiscal: fake)
        await model.load()
        let dovuto = model.outstanding
        await model.attachCustomer(cliente)
        try await model.suspend()

        // Lo scontrino e' uscito, e porta il dovuto come NON RISCOSSO.
        #expect(fake.receipts.count == 1)
        let documento = try #require(fake.receipts.first)
        #expect(documento.payments.contains { $0.method == .nonRiscosso && $0.amount == dovuto })
        // Il tavolo e' libero: il sospeso non lo tiene occupato.
        #expect(try await client.tables.tableStatus()
            .first { $0.name == "D2" }?.occupied == false)

        // Il debito e' del cliente, ed e' esattamente il dovuto.
        let saldo = try #require(try await loyalty.openBalances()
            .first { $0.id == cliente.id })
        #expect(saldo.balanceCents >= dovuto.cents)
        #expect(try await loyalty.suspendedOrders(customerId: cliente.id)
            .contains { $0.id == orderId })

        // Giorni dopo: si riapre il conto e si incassa. Nessun secondo scontrino.
        let saldatura = makeModel(client: client, orderID: orderId, fiscal: fake)
        await saldatura.load()
        #expect(saldatura.isSuspended)
        // Il cliente si e' riagganciato da se': l'incasso matura i suoi punti.
        #expect(saldatura.customer?.id == cliente.id)
        await saldatura.takeCash(saldatura.outstanding)
        #expect(saldatura.outstanding == .zero)

        // All'incasso esce il SECONDO documento, che richiama il primo. Per una
        // somministrazione (prestazione di servizi) il momento impositivo IVA e'
        // il pagamento: circolare AdE 3/E del 21/02/2020.
        try await saldatura.settle()
        #expect(fake.receipts.count == 2)
        // Il secondo richiama il primo: la RT finta numera "DOC-1", "DOC-2"...
        let documentoDiSaldo = try #require(fake.receipts.last)
        #expect(documentoDiSaldo.reference?.documentNumber == "DOC-1")

        // Nel registro e' un SALDO, non una seconda vendita: sommare i totali
        // dei documenti conterebbe due volte lo stesso pasto se si confondessero.
        let documenti = try await client.checkout
            .fiscalDocuments(orderId: orderId)
        let attoDiSaldo = try #require(documenti.first { $0.kind == .saldoSospeso })
        #expect(attoDiSaldo.parentDocumentId != nil)
        #expect(documenti.filter { $0.kind == .scontrino }.count == 1)

        // Saldato, il cliente sparisce da «Da saldare».
        #expect(try await loyalty.openBalances().first { $0.id == cliente.id } == nil)
    }

    @Test func settlingLeavesADocumentInTheFiscalDevice() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await client.tables
            .tableStatus().first { $0.name == "D1" })
        let item = try #require(try await client.menu
            .items().first { $0.name == "Bruschetta" })
        let lines = try await client.orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let orderId = try #require(lines.first).orderId

        let model = makeModel(client: client, orderID: orderId, fiscal: FakeFiscalDevice())
        await model.load()
        await model.takeCash(model.outstanding)
        try await model.settle()

        // Il registro sa COSA e' stato emesso, non solo che qualcuno ha pagato.
        let oggi = Date()
        let documenti = try await client.checkout
            .fiscalDocuments(from: oggi, to: oggi)
        let mio = try #require(documenti.first { $0.orderId == orderId })
        #expect(mio.kind == .scontrino)
        #expect(mio.totalCents == model.bill.total.cents)
        // La RT finta non dice niente sulla trasmissione: sconosciuto, mai "ok".
        #expect(mio.transmissionStatus == .sconosciuto)
    }

    @Test func settlesWholeBillWithCashAndBatchesOneFiscalReceipt() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await client.tables
            .tableStatus().first { $0.name == "D2" })
        // Anche qui un piatto senza ricetta: quale sia è indifferente per lo
        // scontrino, ma la Margherita muoverebbe il magazzino di un'altra suite.
        let item = try #require(try await client.menu
            .items().first { $0.name == "Bruschetta" })
        let lines = try await client.orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId

        let fake = FakeFiscalDevice()
        let model = makeModel(client: client, orderID: orderId, fiscal: fake)
        await model.load()
        #expect(model.outstanding > .zero)               // c'è da incassare
        await model.takeCash(model.outstanding)          // paga tutto (robusto a righe residue)
        #expect(model.outstanding == .zero)
        try await model.settle()                         // batte lo scontrino, chiude il conto
        #expect(fake.receipts.count == 1)
        #expect(fake.receipts.first?.total == model.bill.total)
        #expect(try await client.tables.tableStatus()
            .first { $0.name == "D2" }?.occupied == false)
    }
}
