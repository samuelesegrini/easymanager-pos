import EMReservations
import EMReservationsTesting
@testable import EMReservationsUI
import Foundation
import Testing

/// Quanto resta un gruppo, e l'agenda che si aggiorna da sola.
@MainActor
struct StayTests {
    private let stays = [ReservationStay(minCovers: 1, minutes: 90), ReservationStay(minCovers: 5, minutes: 150)]

    @Test func eachPartyTakesTheStayOfItsSize() {
        #expect(stays.minutes(covers: 2) == 90)
        #expect(stays.minutes(covers: 5) == 150)
        #expect(stays.minutes(covers: 12) == 150)
        #expect([ReservationStay]().minutes(covers: 4) == 120)
    }

    @Test func theAgendaLoadsTheStaysOfTheVenue() async {
        let store = InMemoryReservationsStore()
        await store.imposta(durate: stays)
        let model = ReservationsModel(data: await store.data, staffID: nil)
        await model.load()
        #expect(model.stays == stays)
    }
}
