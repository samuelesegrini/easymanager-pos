import Foundation
import Testing
@testable import EMReservations

private func res(_ name: String, start: Date, hours: Double, table: String? = "1",
                 status: ReservationStatus = .attesa) -> Reservation {
    Reservation(id: UUID(), customerName: name, phone: nil, startsAt: start,
                endsAt: start.addingTimeInterval(hours * 3600), covers: 2,
                tableId: UUID(), tableName: table, status: status, note: nil,
                customerId: nil, orderId: nil)
}

struct SlotTests {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func slotsCoverTheServiceWindow() {
        let s = slots(from: noon, to: noon.addingTimeInterval(3600), step: 1800)
        #expect(s.count == 2)                     // due mezz'ore: [t, t+30']
        #expect(s.first == noon)
    }

    @Test func emptyWindowGivesNoSlots() {
        #expect(slots(from: noon, to: noon, step: 1800).isEmpty)
        #expect(slots(from: noon, to: noon.addingTimeInterval(-3600), step: 1800).isEmpty)
    }

    @Test func groupsReservationsIntoTheirSlot() {
        let a = res("Rossi", start: noon, hours: 2)
        let b = res("Bianchi", start: noon.addingTimeInterval(1800), hours: 2)
        let grouped = group([b, a], into: slots(from: noon, to: noon.addingTimeInterval(3600), step: 1800))
        #expect(grouped[0].items.map(\.customerName) == ["Rossi"])
        #expect(grouped[1].items.map(\.customerName) == ["Bianchi"])
    }

    @Test func keepsEmptySlotsSoTheAgendaShowsGaps() {
        let a = res("Rossi", start: noon, hours: 2)
        let grouped = group([a], into: slots(from: noon, to: noon.addingTimeInterval(3600), step: 1800))
        #expect(grouped.count == 2)
        #expect(grouped[1].items.isEmpty)
    }
}

struct AgendaStartTests {
    @Test func theFirstReservationIsNeverLeftOut() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let alle = { (h: Int, m: Int) in
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: h, minute: m)))
        }
        let prima = try alle(19, 30)

        let from = agendaStart(for: prima, calendar: calendar)
        #expect(from == (try alle(19, 0)))
        #expect(agendaStart(for: from, calendar: calendar) == from)

        let grouped = group([res("Rossi", start: prima, hours: 2)],
                            into: slots(from: from, to: prima.addingTimeInterval(1800)))
        #expect(grouped.flatMap(\.items).map(\.customerName) == ["Rossi"])
    }
}

struct OverlapTests {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func detectsOverlapOnlyWhenWindowsCross() {
        let a = res("Rossi", start: noon, hours: 2)
        let b = res("Bianchi", start: noon.addingTimeInterval(3600), hours: 2)  // accavallata
        let c = res("Verdi", start: noon.addingTimeInterval(7200), hours: 1)    // attaccata, non accavallata
        #expect(overlaps(a, b))
        #expect(!overlaps(a, c))    // fine == inizio non è sovrapposizione, come `&&` sul DB
    }

    @Test func conflictIgnoresOtherTablesAndDeadReservations() {
        let start = noon
        let mine = res("Rossi", start: start, hours: 2, table: "1")
        let sameTable = Reservation(
            id: UUID(), customerName: "Bianchi", phone: nil,
            startsAt: start.addingTimeInterval(1800), endsAt: start.addingTimeInterval(9000),
            covers: 2, tableId: mine.tableId, tableName: "1", status: .attesa,
            note: nil, customerId: nil, orderId: nil)
        let noShow = Reservation(
            id: UUID(), customerName: "Neri", phone: nil,
            startsAt: start, endsAt: start.addingTimeInterval(7200),
            covers: 2, tableId: mine.tableId, tableName: "1", status: .noShow,
            note: nil, customerId: nil, orderId: nil)
        let otherTable = res("Verdi", start: start, hours: 2, table: "2")

        // Stesso tavolo e finestra incrociata -> conflitto.
        #expect(conflict(for: mine, among: [sameTable]) != nil)
        // Un no_show non occupa più lo slot (come il WHERE del vincolo).
        #expect(conflict(for: mine, among: [noShow]) == nil)
        // Un altro tavolo non c'entra.
        #expect(conflict(for: mine, among: [otherTable]) == nil)
        // Se stessa: una prenotazione non è in conflitto con sé.
        #expect(conflict(for: mine, among: [mine]) == nil)
    }
}

@Test func aCancelledReservationFreesItsTable() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let mine = res("Rossi", start: start, hours: 2)
    let cancelled = Reservation(
        id: UUID(), customerName: "Neri", phone: nil, startsAt: start,
        endsAt: start.addingTimeInterval(7200), covers: 2, tableId: mine.tableId,
        tableName: "1", status: .disdetta, note: nil, customerId: nil, orderId: nil)
    #expect(!ReservationStatus.disdetta.occupiesSlot)
    #expect(conflict(for: mine, among: [cancelled]) == nil)
}
