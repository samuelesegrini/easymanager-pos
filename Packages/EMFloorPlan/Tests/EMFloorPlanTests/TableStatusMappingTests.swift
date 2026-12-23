import Foundation
import Testing
import EMDesignSystem
@testable import EMFloorPlan
@testable import EMFloorPlanUI

/// La regola di precedenza della mappa, finalmente provabile.
///
/// Era una catena di `if` dentro `FloorPlanView.tint(_:)`: funzionava, ma non
/// c'era modo di dimostrarlo, e il caso che sbagliava — occupato **e** con
/// piatti al passe — era proprio quello che mostrava due colori insieme.
struct FloorTableMappingTests {
    private func tavolo(occupied: Bool = false, reservedAt: Date? = nil,
                        readyCount: Int = 0, billRequestedAt: Date? = nil,
                        cleaningSince: Date? = nil) -> FloorTable {
        FloorTable(tableId: UUID(), roomId: UUID(), name: "7", seats: 4,
                    posX: 0, posY: 0, shape: "square",
                    orderId: occupied ? UUID() : nil,
                    covers: occupied ? 4 : nil,
                    openedAt: occupied ? Date() : nil,
                    occupied: occupied, reservedAt: reservedAt,
                    reservedName: reservedAt != nil ? "Bianchi" : nil,
                    readyCount: readyCount, billRequestedAt: billRequestedAt,
                    cleaningSince: cleaningSince)
    }

    @Test func aTableToCleanComesBeforeItsReservation() {
        let stato = EMStatus(table: tavolo(reservedAt: Date(), cleaningSince: Date()))
        #expect(stato.role == .attesa)
        #expect(stato.priority == PrecedenzaTavolo.daPulire)
        #expect(PrecedenzaTavolo.daPulire > PrecedenzaTavolo.prenotato)
        #expect(PrecedenzaTavolo.occupato > PrecedenzaTavolo.daPulire)
        // Riaperto prima che qualcuno lo segnasse pulito: c'è gente seduta.
        #expect(EMStatus(table: tavolo(occupied: true, cleaningSince: Date())).role == .corso)
    }

    @Test func aTableToCleanSurvivesTheLocalCopy() throws {
        let table = tavolo(cleaningSince: Date(timeIntervalSince1970: 1_000))
        let copy = try JSONDecoder().decode(FloorTable.self, from: JSONEncoder().encode(table))
        #expect(copy == table)
    }

    @Test func aTableThatAskedForTheBillSaysSo() {
        let stato = EMStatus(table: tavolo(occupied: true, billRequestedAt: Date()))
        #expect(stato.role == .attesa)
        #expect(stato.priority == PrecedenzaTavolo.contoChiesto)
    }

    /// Il piatto al passe si raffredda, il conto aspetta un minuto.
    @Test func aReadyDishWinsOverTheBill() {
        let stato = EMStatus(table: tavolo(occupied: true, readyCount: 1, billRequestedAt: Date()))
        #expect(stato.priority == PrecedenzaTavolo.daServire)
        #expect(PrecedenzaTavolo.contoChiesto > PrecedenzaTavolo.occupato)
    }

    @Test func anEmptyTableIsAtRest() {
        #expect(EMStatus(table: tavolo()).role == .quiete)
    }

    @Test func aBookedTableIsScheduledNotUrgent() {
        #expect(EMStatus(table: tavolo(reservedAt: Date())).role == .programmato)
    }

    /// Gente che mangia è servizio normale, non un allarme: era arancione e
    /// diventa `corso`.
    @Test func anOccupiedTableIsWorkInProgress() {
        #expect(EMStatus(table: tavolo(occupied: true)).role == .corso)
    }

    /// **Il caso che rompeva la mappa.** Prima: arancione con sopra una capsula
    /// blu, e il blu era anche il colore del prenotato. Adesso è uno stato solo.
    @Test func aTableWithFoodAtThePassIsASingleLoudState() {
        let stato = EMStatus(table: tavolo(occupied: true, readyCount: 3))
        #expect(stato.role == .richiamo)
        #expect(stato.priority == PrecedenzaTavolo.daServire)
    }

    @Test func servingBeatsEverythingElse() {
        let tutto = tavolo(occupied: true, reservedAt: Date(), readyCount: 1)
        #expect(EMStatus(table: tutto).role == .richiamo)
    }

    /// Un tavolo in servizio resta in servizio anche se ha una prenotazione più
    /// tardi: la sala perderebbe di vista chi sta mangiando adesso.
    @Test func serviceNowBeatsABookingLater() {
        let stato = EMStatus(table: tavolo(occupied: true, reservedAt: Date()))
        #expect(stato.role == .corso)
    }

    @Test func prioritiesAreStrictlyOrdered() {
        #expect(PrecedenzaTavolo.daServire > PrecedenzaTavolo.occupato)
        #expect(PrecedenzaTavolo.occupato > PrecedenzaTavolo.prenotato)
        #expect(PrecedenzaTavolo.prenotato > PrecedenzaTavolo.libero)
    }
}
