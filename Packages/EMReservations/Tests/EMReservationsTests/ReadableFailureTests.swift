import Foundation
import Testing
@testable import EMReservations
@testable import EMReservationsUI

/// Il rifiuto del database arriva come codice: la frase per la sala si
/// costruisce da lì, perché il messaggio non attraversa l'adattatore.
@Suite("Errori delle prenotazioni in italiano")
struct ReadableFailureTests {
    @Test("La capienza superata si dice per quello che è")
    @MainActor
    func capienza() {
        let frase = ReservationsModel.readable(ReservationsDataFailure.backend("EMCAP"))
        #expect(frase.contains("capienza"))
    }

    @Test("Il tavolo già prenotato si riconosce dal codice del vincolo")
    @MainActor
    func tavoloOccupato() {
        let frase = ReservationsModel.readable(ReservationsDataFailure.backend("23P01"))
        #expect(frase == "Il tavolo è già prenotato in quell'orario.")
    }
}
