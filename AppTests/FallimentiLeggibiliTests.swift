import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
@testable import EasyManager

/// Cosa legge chi sta lavorando quando qualcosa non riesce.
///
/// Prima queste schermate stampavano `error.localizedDescription`. Su un `enum`
/// che non conforma `LocalizedError` è il ponte NSError, e quello che arrivava
/// sullo schermo di un ristorante era «The operation couldn't be completed.
/// (EasyManager.AdminDataFailure error 0.)» — in inglese, in un'app che parla
/// italiano, e proprio sul caso in cui riprovare stampa il documento due volte.
@Suite("Fallimenti leggibili")
struct FallimentiLeggibiliTests {
    private static let tutti: [AdminDataFailure] = [
        .cancelled, .mutationMayHaveCommitted("cancelled"), .unavailable("timeout"),
        .unauthenticated, .notFound("tavolo"), .rejected("42501"),
        .invalidResponse("payload"), .backend("500")
    ]

    @Test("Nessun fallimento mostra il ponte NSError")
    func noFailureShowsTheNSErrorBridge() {
        for failure in Self.tutti {
            let testo = failure.displayMessage
            #expect(!testo.contains("couldn’t be completed"))
            #expect(!testo.contains("couldn't be completed"))
            #expect(!testo.contains("AdminDataFailure"))
            #expect(!testo.isEmpty)
        }
    }

    @Test("L'esito incerto si dice per intero, e non si confonde con un rifiuto")
    func theUncertainOutcomeIsStatedInFull() {
        let incerto = AdminDataFailure.mutationMayHaveCommitted("cancelled").displayMessage
        let rifiutato = AdminDataFailure.rejected("42501").displayMessage

        #expect(incerto != rifiutato)
        #expect(incerto.contains("incerto"))
        #expect(incerto.lowercased().contains("verifica"))
    }

    @Test("Un fallimento sa costruire il proprio avviso")
    func aFailureBuildsItsOwnNotice() {
        let avviso = EMNoticeState(.errore, AdminDataFailure.unauthenticated)

        #expect(avviso.kind == .errore)
        #expect(avviso.text == AdminDataFailure.unauthenticated.displayMessage)
    }

    @Test("Un errore di tipo ignoto dice una cosa vera, non il nome di un tipo Swift")
    func anUnknownErrorStillSaysSomethingTrue() {
        struct Sconosciuto: Error {}

        let testo = (Sconosciuto() as any Error).messaggioPerOperatore

        #expect(!testo.contains("Sconosciuto"))
        #expect(!testo.contains("couldn’t be completed"))
        #expect(!testo.isEmpty)
    }

    @Test("Un fallimento che sa dirsi lo dice anche attraverso il ponte")
    func aReadableFailureIsFoundThroughTheBridge() {
        let hardware: any Error = HardwareIssue.paperOut

        #expect(hardware.messaggioPerOperatore == HardwareIssue.paperOut.displayMessage)
    }

    @Test("La postazione fallisce nel vocabolario dell'app, non in quello di EMCore")
    func theStationSeamFailsInTheAppVocabulary() async {
        var sessione = PreviewStationSession()
        sessione.failure = .mutationMayHaveCommitted("cancelled")

        do {
            _ = try await sessione.restore()
            Issue.record("doveva fallire")
        } catch {
            // Il tipo è quello dell'app: con un `throws` nudo qui arrivava
            // `EMCoreError` e la vista ne stampava la descrizione NSError.
            #expect(error == .mutationMayHaveCommitted("cancelled"))
            #expect(error.displayMessage.contains("incerto"))
        }
    }
}
