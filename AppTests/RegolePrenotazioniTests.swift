import EMCoreDomain
import Foundation
import Testing
@testable import EasyManager

@Suite("Orari e pagina di prenotazione")
@MainActor
struct RegolePrenotazioniTests {
    @Test("Le righe per giorno diventano fasce, e tornano com'erano")
    func fasce() async throws {
        let data = PreviewBookingRulesData()
        let model = RegolePrenotazioniModel(data: data)
        await model.carica()
        #expect(model.fasce.map(\.giorni) == [[6, 7], [2, 3, 4, 5, 6, 7]])
        #expect(model.fasce.first?.prima == 12 * 60 + 30)

        model.fasce[1].giorni.remove(2)
        model.fasce[1].ultima = 22 * 60 + 5
        await model.salva()
        #expect(model.salvate)

        let salvate = try await data.rules()
        #expect(salvate.hours.count == 7)
        #expect(salvate.hours.last == .init(weekday: 7, firstSeating: "19:30", lastSeating: "22:05"))
        #expect(!salvate.hours.contains { $0.weekday == 2 })
    }

    @Test("La pagina non si accende senza telefono o senza orari")
    func paginaIncompleta() async {
        let model = RegolePrenotazioniModel(data: PreviewBookingRulesData(rules: BookingRules()))
        await model.carica()
        #expect(model.problema == nil)
        model.regole.onlineEnabled = true
        model.regole.venueName = "Da Mario"
        #expect(model.problema != nil)
        model.regole.venuePhone = "055 1"
        #expect(model.problema != nil)
        model.aggiungiFascia()
        #expect(model.problema == nil)
        model.fasce[0].ultima = model.fasce[0].prima - 1
        #expect(model.problema != nil)
        await model.salva()
        #expect(!model.salvate)
    }

    @Test("La durata per tutti non si toglie")
    func durate() async {
        let model = RegolePrenotazioniModel(data: PreviewBookingRulesData())
        await model.carica()
        model.aggiungiDurata()
        #expect(model.durate.map(\.daCoperti) == [1, 5, 7])
        model.togliDurate([0, 1])
        #expect(model.durate.map(\.daCoperti) == [1, 7])
    }

    @Test("Un giorno di chiusura si aggiunge una volta sola")
    func chiusure() async throws {
        let model = RegolePrenotazioniModel(data: PreviewBookingRulesData())
        await model.carica()
        let natale = try #require(RegolePrenotazioniModel.data("2027-12-25"))
        model.aggiungiChiusura(natale)
        model.aggiungiChiusura(natale)
        #expect(model.regole.closedDays == ["2027-12-25"])
    }

    @Test("Senza le regole lette non si salva niente sopra quelle vere")
    func nonLette() async {
        let model = RegolePrenotazioniModel(data: PreviewBookingRulesData(failure: .unavailable("unavailable")))
        await model.carica()
        #expect(model.avviso != nil)
        #expect(!model.caricate)
        await model.salva()
        #expect(!model.salvate)
    }
}
