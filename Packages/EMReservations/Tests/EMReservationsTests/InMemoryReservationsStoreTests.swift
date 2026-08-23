import Testing
import Foundation
import EMCoreDomain
import EMReservations
import EMReservationsTesting

/// L'adapter deterministico, guidato come lo guiderebbe chi integra.
@Suite("Doppio dell'agenda")
struct InMemoryReservationsStoreTests {
    @Test("Una prenotazione salvata si registra con nome e coperti")
    func aSavedReservationIsRecorded() async throws {
        let store = InMemoryReservationsStore()

        _ = try await store.data.save(
            id: nil, customerName: "Bianchi", phone: nil,
            startsAt: Date(timeIntervalSince1970: 0),
            endsAt: Date(timeIntervalSince1970: 3_600),
            covers: 4, tableId: nil, note: nil, customerId: nil
        )

        let salvate = await store.salvate
        #expect(salvate.count == 1)
        #expect(salvate.first?.customerName == "Bianchi")
        #expect(salvate.first?.covers == 4)
    }

    @Test("Sedere una prenotazione si registra")
    func seatingIsRecorded() async throws {
        let store = InMemoryReservationsStore()
        let prenotazione = UUID()

        _ = try await store.data.seat(id: prenotazione, waiterID: nil)

        #expect(await store.sedute == [prenotazione])
    }

    @Test("Un giorno senza prenotazioni è un'agenda vuota, non un errore")
    func anEmptyDayIsAnEmptyAgenda() async throws {
        let store = InMemoryReservationsStore()

        let agenda = try await store.data.agenda(day: Date(timeIntervalSince1970: 0))

        #expect(agenda.reservations.isEmpty)
    }

    @Test("Lo stato di errore si disegna senza staccare un cavo")
    func theFailureStateNeedsNoUnpluggedCable() async {
        let store = InMemoryReservationsStore(failure: .unavailable("timeout"))

        await #expect(throws: ReservationsDataFailure.self) {
            try await store.data.agenda(day: Date(timeIntervalSince1970: 0))
        }
    }
}
