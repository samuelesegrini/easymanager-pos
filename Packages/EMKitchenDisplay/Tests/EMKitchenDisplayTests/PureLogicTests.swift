import Foundation
import Testing
@testable import EMKitchenDisplay
import EMKitchenDisplayTesting

struct WaitLevelTests {
    @Test func escalatesAtThresholds() {
        let t = WaitThresholds(warning: 480, late: 900)
        #expect(WaitLevel.of(ageSeconds: 0, thresholds: t) == .calmo)
        #expect(WaitLevel.of(ageSeconds: 479, thresholds: t) == .calmo)
        #expect(WaitLevel.of(ageSeconds: 480, thresholds: t) == .attesa)
        #expect(WaitLevel.of(ageSeconds: 899, thresholds: t) == .attesa)
        #expect(WaitLevel.of(ageSeconds: 900, thresholds: t) == .ritardo)
    }
}

struct LineStatusNextTests {
    @Test func advancesThroughToServed() {
        #expect(OrderLineStatus.inviata.next == .inPreparazione)
        #expect(OrderLineStatus.inPreparazione.next == .pronta)
        #expect(OrderLineStatus.pronta.next == .servita)
        #expect(OrderLineStatus.servita.next == nil)
    }
}

struct KitchenTicketTests {
    @Test func groupsByOrderOldestFirstLinesByCourse() {
        let a = UUID(), b = UUID()
        let lines = [
            KitchenLine.preview("Dolce", course: 2, ageSeconds: 100, table: "1", order: a),
            KitchenLine.preview("Primo", course: 1, ageSeconds: 100, table: "1", order: a),
            KitchenLine.preview("Antipasto", ageSeconds: 500, table: "2", order: b),
        ]
        let tickets = kitchenTickets(from: lines)
        #expect(tickets.map(\.tableName) == ["2", "1"])              // b più vecchio -> primo
        #expect(tickets[1].lines.map(\.itemName) == ["Primo", "Dolce"]) // portata 1 poi 2
    }
}

struct KitchenAggregateTests {
    @Test func sumsTodoByDishAndIgnoresReady() throws {
        let lines = [
            KitchenLine.preview("Frittura", qty: 3, status: .inviata),
            KitchenLine.preview("Frittura", qty: 2, status: .inPreparazione),
            KitchenLine.preview("Frittura", qty: 9, status: .pronta),   // pronta: esclusa
            KitchenLine.preview("Insalata", qty: 1, status: .inviata),
        ]
        let aggs = kitchenAggregates(from: lines)
        let frittura = try #require(aggs.first { $0.itemName == "Frittura" })
        #expect(frittura.totalQuantity == 5)
        #expect(aggs.contains { $0.itemName == "Insalata" && $0.totalQuantity == 1 })
    }
}

struct KitchenOverviewTests {
    @Test func countsTicketsStatusesAndOldestWait() {
        let now = Date(timeIntervalSince1970: 10_000)
        let a = UUID(), b = UUID()
        let lines = [
            KitchenLine(id: UUID(), orderId: a, itemName: "X", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .inviata,
                        createdAt: now.addingTimeInterval(-120), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-120), tableName: "1"),
            KitchenLine(id: UUID(), orderId: a, itemName: "Y", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .pronta,
                        createdAt: now.addingTimeInterval(-30), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-120), tableName: "1"),
            KitchenLine(id: UUID(), orderId: b, itemName: "Z", quantity: 1, variants: [],
                        note: nil, department: "cucina", course: 1, status: .inPreparazione,
                        createdAt: now.addingTimeInterval(-300), channel: .sala,
                        orderOpenedAt: now.addingTimeInterval(-300), tableName: "2"),
        ]
        let o = kitchenOverview(from: lines, now: now)
        #expect(o.ticketCount == 2)
        #expect(o.inviate == 1)
        #expect(o.inPreparazione == 1)
        #expect(o.pronte == 1)
        #expect(o.oldestWaitSeconds == 300)
    }
}
