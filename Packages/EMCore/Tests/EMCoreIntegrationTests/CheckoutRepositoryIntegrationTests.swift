import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite(.enabled(if: integrationEnabled), .serialized)
struct CheckoutRepositoryIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        try await enterShift(client)
        return client
    }

    @Test func recordsPaymentsAndClosesOrderWhenSettled() async throws {
        let client = try await loggedCassa()
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuCatalog(client: client)
            .items().first { $0.name == "Margherita" })
        let orders = Orders(client: client)
        let lines = try await orders.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 2)])
        let orderId = try #require(lines.first).orderId
        #expect(lines.first!.vatRate >= 0)   // snapshot presente

        let checkout = CheckoutLedger(client: client)
        // Totale reale dell'ordine (robusto a righe residue di run precedenti) e
        // conteggio pagamenti di partenza: il test salda tutto e si ripulisce da solo.
        let total = try await orders.lines(orderId: orderId).reduce(0) { $0 + $1.unitPriceCents * $1.quantity }
        let before = try await checkout.payments(orderId: orderId).count
        _ = try await checkout.recordPayment(orderId: orderId, method: .contanti,
            amountCents: total / 2, posReference: nil, fiscalDocument: nil,
            staffId: nil, customerId: nil)
        #expect(try await checkout.payments(orderId: orderId).count == before + 1)
        #expect(try await Tables(client: client).tableStatus()
            .first { $0.name == "D1" }?.occupied == true)   // ancora aperto

        _ = try await checkout.recordPayment(orderId: orderId, method: .pos,
            amountCents: total - total / 2, posReference: "TXN", fiscalDocument: nil,
            staffId: nil, customerId: nil)
        try await checkout.stampFiscalDocument(orderId: orderId, document: "DOC")
        #expect(try await Tables(client: client).tableStatus()
            .first { $0.name == "D1" }?.occupied == false)   // saldato -> tavolo libero
    }

    /// La chiusura porta via i documenti battuti fin lì, e l'esito dell'invio va
    /// su quelli: non sul giorno in cui lo si chiede.
    @Test func aClosingOwnsItsDocuments() async throws {
        let checkout = CheckoutLedger(client: try await loggedCassa())
        func scontrino() async throws -> UUID {
            try await checkout.recordFiscalDocument(
                kind: .scontrino, orderId: nil, parentDocumentId: nil, docNumber: "0001", totalCents: 100,
                transmissionStatus: .sconosciuto, transmissionDetail: nil, rawResponse: nil, staffId: nil)
        }
        func esito(_ id: UUID) async throws -> TransmissionStatus? {
            try await checkout.fiscalDocuments(from: .now.addingTimeInterval(-86_400), to: .now)
                .first { $0.id == id }?.transmissionStatus
        }
        let prima = try await scontrino()
        let chiusura = UUID()
        let quanti = try await checkout.recordFiscalClosing(id: chiusura, secondsAgo: 0, fromPanel: false)
        #expect(quanti >= 1)
        #expect(try await checkout.recordFiscalClosing(id: chiusura, secondsAgo: 0, fromPanel: false) == quanti)
        let dopo = try await scontrino()

        let ultima = try #require(try await checkout.latestFiscalClosings(limit: 1).first)
        #expect(ultima.id == chiusura)
        #expect(ultima.verifiedAt == nil)
        #expect(try await checkout.setTransmissionStatus(
            closingId: chiusura, status: .ok, detail: "esito 0", raw: "<x/>") == quanti)
        #expect(try await esito(prima) == .ok)
        #expect(try await esito(dopo) == .sconosciuto)
        #expect(try await checkout.latestFiscalClosings(limit: 1).first?.transmissionStatus == .ok)
    }
}
