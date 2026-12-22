import Foundation
import Testing
import EMCoreDomain
@testable import EasyManager

/// L'avviso all'iPad rimasto indietro rispetto al database.
@MainActor
@Suite("Versione minima dell'app")
struct VersioneTests {
    private func modello(_ sessione: PreviewStationSession, versione: String?) -> AppModel {
        AppModel(session: sessione, orderDelivery: .preview, data: .preview,
                 version: versione.flatMap(AppVersion.init))
    }

    private func sessione(minimo: String) throws -> PreviewStationSession {
        var sessione = PreviewStationSession()
        sessione.minimumVersion = try #require(AppVersion(minimo))
        return sessione
    }

    @Test("Un'app più vecchia del database lo dice già all'avvio, e lascia lavorare")
    func vecchia() async throws {
        let model = modello(try sessione(minimo: "0.10.0"), versione: "0.9.0")
        await model.start()
        #expect(model.requiredVersion?.description == "0.10.0")

        await model.unlock(staff: .previewMario, pin: "1111")
        guard case .ready = model.phase else {
            Issue.record("l'avviso non deve bloccare la postazione")
            return
        }
    }

    @Test("Un'app aggiornata, o più nuova, non avvisa", arguments: ["0.7.0", "0.7.1", "1.0.0"])
    func aggiornata(versione: String) async throws {
        let model = modello(try sessione(minimo: "0.7.0"), versione: versione)
        await model.start()
        #expect(model.requiredVersion == nil)
    }

    @Test("Senza risposta dal database non si avvisa a caso")
    func senzaRisposta() async throws {
        var sessione = try sessione(minimo: "9.0.0")
        sessione.failure = .unavailable("timeout")
        let model = modello(sessione, versione: "0.7.0")
        await model.start()
        #expect(model.requiredVersion == nil)
    }
}
