import Foundation
import Testing
import EMCore
@testable import EMReservations

private struct AlternateReservationsData: ReservationsData {
    let value: ReservationAgenda

    func agenda(day: Date) async throws(ReservationsDataFailure) -> ReservationAgenda { value }
    func save(
        id: UUID?, customerName: String, phone: String?, startsAt: Date,
        endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
    ) async throws(ReservationsDataFailure) -> UUID { UUID() }
    func setStatus(
        id: UUID, status: ReservationStatus
    ) async throws(ReservationsDataFailure) {}
    func seat(id: UUID, waiterID: UUID?) async throws(ReservationsDataFailure) -> UUID { UUID() }
}

@MainActor @Test func reservationsLoadsOneAgendaFromAlternateAdapter() async {
    let agenda = ReservationAgenda(reservations: [], tables: [])
    let model = ReservationsModel(
        data: AlternateReservationsData(value: agenda),
        staffID: nil,
        day: Date(timeIntervalSince1970: 0)
    )

    await model.load()

    #expect(model.reservations == agenda.reservations)
    #expect(model.tables == agenda.tables)
}
