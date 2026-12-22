import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
@testable import EasyManager

/// Il registro delle azioni sensibili, senza montare la view.
@Suite("Registro delle azioni")
struct RegistroTests {
    @Test("Gli accessi si nascondono finché non li si chiede")
    @MainActor
    func accessiNascosti() async {
        let model = RegistroModel(data: PreviewActionLogData())
        await model.carica()
        #expect(model.voci.count == 5)
        #expect(model.visibili.map(\.action) == [.annullamento, .sconto, .prezzoLibero])
        model.mostraAccessi = true
        #expect(model.visibili.count == 5)
        #expect(model.pinErrati == 1)
    }

    @Test("La giornata va da mezzanotte a mezzanotte di Roma")
    func intervallo() {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "Europe/Rome")!
        let sera = calendario.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 23, minute: 30))!
        let (da, a) = RegistroModel.intervallo(sera)
        #expect(calendario.component(.hour, from: da) == 0)
        #expect(calendario.component(.day, from: da) == 16)
        #expect(a.timeIntervalSince(da) == 86_400)
    }

    @Test("Ogni azione ha un titolo e un simbolo suoi")
    func vocabolario() {
        let titoli = Set(ActionKind.allCases.map(RegistroModel.titolo))
        let simboli = Set(ActionKind.allCases.map(RegistroModel.simbolo))
        #expect(titoli.count == ActionKind.allCases.count)
        #expect(simboli.count == ActionKind.allCases.count)
        #expect(RegistroModel.ruolo(.annullamento) == .urgenza)
        #expect(RegistroModel.ruolo(.turnoAperto) == .neutro)
    }

    @Test("Un errore del server non svuota il registro letto prima")
    @MainActor
    func errore() async {
        let model = RegistroModel(data: PreviewActionLogData(failure: .rejected("forbidden")))
        await model.carica()
        #expect(model.errore == .rejected("forbidden"))
        #expect(model.errore?.displayMessage.contains("PIN") == true)
    }

    @Test("Il registro è una sezione del solo admin")
    func soloAdmin() {
        #expect(RoleSection.forRole(.admin).contains(.registro))
        for ruolo in [StationRole.sala, .cassa, .cucina] {
            #expect(!RoleSection.forRole(ruolo).contains(.registro))
        }
        #expect(RoleSection.forRole(.admin).contains(.incasso), "il titolare vede anche il report")
    }

    @Test("I permessi applicati dal server sono tutti assegnabili")
    @MainActor
    func permessiAssegnabili() {
        for permesso in ["titolare", "cassiere", "sconto", "annulla_conto", "reso", "prezzo_libero"] {
            #expect(PersonaleEditorView.assegnabili.contains(permesso))
        }
        #expect(PersonaleEditorView.etichetta("annulla_conto") == "Annulla conto")
    }
}
