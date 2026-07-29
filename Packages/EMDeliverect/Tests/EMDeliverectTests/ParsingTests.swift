import Foundation
import Testing
import EMIntegrationsKit
@testable import EMDeliverect

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json"))
    return try Data(contentsOf: url)
}

struct DeliverectParsingTests {
    let driver = DeliverectProvider(configuration: .init(apiBase: URL(string: "https://api.example")!,
                                                         token: "finto"))

    @Test func mapsOrderIdentityCustomerAndLines() throws {
        let order = try driver.parseOrder(fixture("order_simple"))
        #expect(order.source == "deliverect")
        // L'identità è quella del CANALE (channelOrderId), non l'id interno di
        // Deliverect: è ciò che l'operatore vede e che il portale riusa nei retry.
        #expect(order.externalRef == "GLOVO-8871")
        #expect(order.customerName == "Mario Rossi")
        #expect(order.lines.count == 2)
        #expect(order.lines[0] == ExternalOrderLine(externalItemRef: "SKU-MARGHERITA",
                                                    quantity: 2, note: "senza basilico"))
        #expect(order.lines[1].note == nil)
        #expect(order.scheduledAt == nil)          // ordine immediato
    }

    @Test func keepsTheScheduledTimeWhenPresent() throws {
        let order = try driver.parseOrder(fixture("order_scheduled"))
        let expected = ISO8601DateFormatter().date(from: "2026-08-15T19:30:00Z")
        #expect(order.scheduledAt == expected)
        #expect(order.externalRef == "DELIVEROO-991")
    }

    @Test func refusesAPayloadWithoutLinesInsteadOfInventingAnEmptyOrder() throws {
        // Un ordine senza righe non è un ordine: meglio un errore leggibile che
        // una comanda vuota che arriva in cucina.
        #expect(throws: IntegrationError.self) {
            try driver.parseOrder(fixture("order_malformed"))
        }
    }

    @Test func refusesGarbage() throws {
        #expect(throws: IntegrationError.self) {
            try driver.parseOrder(Data("non json".utf8))
        }
    }
}
