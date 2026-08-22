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

/// L'adapter su EMCore è il punto in cui il vocabolario cambia proprietario.
@Suite("EMCoreReservationsData: traduzione dei fallimenti")
struct EMCoreReservationsDataFailureTests {
    private let data = EMCoreReservationsData(
        reservations: EMCoreClient.unavailable.reservations
    )

    @Test("Un backend irraggiungibile diventa .unavailable, non un errore EMCore")
    func unreachableBackendBecomesFeatureVocabulary() async {
        do {
            _ = try await data.agenda(day: Date(timeIntervalSince1970: 0))
            Issue.record("la lettura doveva fallire")
        } catch {
            #expect(error == .unavailable("unavailable"))
            #expect(error.mutationDisposition == .notSent)
        }
    }

    @Test("Sedere una prenotazione non partita è non inviato")
    func seatReportsItsDisposition() async {
        do {
            _ = try await data.seat(id: UUID(), waiterID: nil)
            Issue.record("l'operazione doveva fallire")
        } catch {
            #expect(error.mutationDisposition == .notSent)
        }
    }
}
