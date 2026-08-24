import Foundation
import Testing
@testable import EMIntegrationsKit

struct IntegrationErrorTests {
    @Test func everyCaseHasAReadableMessage() {
        let cases: [IntegrationError] = [
            .malformedPayload("manca items"), .unknownItem("SKU-9"),
            .notConfigured, .rejected("ordine scaduto"), .notReachable("api.example"),
        ]
        for e in cases {
            #expect(!e.displayMessage.isEmpty)
            // Il messaggio è per l'operatore: niente gergo da protocollo nudo.
            #expect(e.displayMessage.first?.isUppercase == true)
        }
    }

    @Test func messagesCarryTheDetailThatMakesThemActionable() {
        #expect(IntegrationError.unknownItem("SKU-9").displayMessage.contains("SKU-9"))
        #expect(IntegrationError.notReachable("api.example").displayMessage.contains("api.example"))
    }
}

struct ExternalModelTests {
    @Test func ordersAreValueTypesComparableByContent() {
        let a = ExternalOrder(source: "deliverect", externalRef: "R1", customerName: "Rossi",
                              covers: 2, lines: [ExternalOrderLine(externalItemRef: "S1", quantity: 2)])
        let b = ExternalOrder(source: "deliverect", externalRef: "R1", customerName: "Rossi",
                              covers: 2, lines: [ExternalOrderLine(externalItemRef: "S1", quantity: 2)])
        #expect(a == b)
    }

    @Test func scheduledOrdersKeepTheirTime() {
        let when = Date(timeIntervalSince1970: 1_800_000_000)
        let o = ExternalOrder(source: "deliverect", externalRef: "R2", customerName: nil,
                              covers: 1, lines: [], scheduledAt: when)
        #expect(o.scheduledAt == when)
        #expect(ExternalOrder(source: "d", externalRef: "R3", customerName: nil,
                              covers: 1, lines: []).scheduledAt == nil)
    }

    @Test func reservationsCarryNoTable() throws {
        // Il tipo non ha proprio un campo tavolo: un portale non può assegnarlo.
        let json = try JSONEncoder().encode(
            ExternalReservation(source: "thefork", externalRef: "T1", customerName: "Anna",
                                phone: nil, startsAt: Date(), endsAt: Date().addingTimeInterval(3600),
                                covers: 2))
        let text = String(decoding: json, as: UTF8.self)
        #expect(!text.lowercased().contains("table"))
    }
}
