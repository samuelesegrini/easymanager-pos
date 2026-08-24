import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// La frase che Siri pronuncia è l'unica logica dell'intent: qui si blocca il
/// singolare/plurale e i due casi limite (nessun tavolo, tutti occupati).
@Suite struct TableAvailabilitySummaryTests {
    private func table(seats: Int, occupied: Bool) -> TableStatus {
        TableStatus(tableId: UUID(), roomId: UUID(), name: "T", seats: seats,
                    posX: 0, posY: 0, shape: "square", orderId: occupied ? UUID() : nil,
                    covers: occupied ? seats : nil, openedAt: nil, occupied: occupied)
    }

    @Test func noTablesConfigured() {
        #expect(tableAvailabilitySummary([]) == "Nessun tavolo configurato.")
    }

    @Test func allOccupied() {
        let s = [table(seats: 4, occupied: true), table(seats: 2, occupied: true)]
        #expect(tableAvailabilitySummary(s) == "Nessun tavolo libero: sono tutti occupati.")
    }

    @Test func oneFreeIsSingular() {
        let s = [table(seats: 2, occupied: false),
                 table(seats: 4, occupied: true),
                 table(seats: 4, occupied: true)]
        #expect(tableAvailabilitySummary(s) == "1 tavolo libero su 3 (2 posti).")
    }

    @Test func severalFreeArePlural() {
        let s = [table(seats: 2, occupied: false),
                 table(seats: 4, occupied: false),
                 table(seats: 4, occupied: true)]
        #expect(tableAvailabilitySummary(s) == "2 tavoli liberi su 3 (6 posti).")
    }

    @Test func onePostoIsSingular() {
        let s = [table(seats: 1, occupied: false), table(seats: 4, occupied: true)]
        #expect(tableAvailabilitySummary(s) == "1 tavolo libero su 2 (1 posto).")
    }
}
