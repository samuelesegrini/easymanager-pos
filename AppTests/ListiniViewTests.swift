import Testing
import Foundation
import EMCore
@testable import EasyManager

/// La validazione dell'editor di listini senza montare la view.
@Suite("Editor listini")
struct ListiniViewTests {
    private func listino(name: String = "Pranzo", from: String? = nil, to: String? = nil,
                         weekdays: [Int]? = nil) -> PriceList {
        PriceList(id: UUID(), name: name, channel: nil,
                  activeFrom: from, activeTo: to, weekdays: weekdays, isDefault: false)
    }

    @Test("Un listino senza nome non si salva")
    func rejectsEmptyName() {
        #expect(ListiniView.validate(listino(name: "   ")) == .nomeMancante)
    }

    @Test("Una fascia oraria a metà non si salva: o entrambe o nessuna")
    func rejectsHalfWindow() {
        #expect(ListiniView.validate(listino(from: "18:00:00", to: nil)) == .fasciaIncompleta)
        #expect(ListiniView.validate(listino(from: nil, to: "22:00:00")) == .fasciaIncompleta)
    }

    @Test("Un elenco di giorni vuoto non si salva: vuoto vuol dire mai")
    func rejectsEmptyWeekdays() {
        #expect(ListiniView.validate(listino(weekdays: [])) == .giorniVuoti)
    }

    @Test("Un giorno fuori dalla settimana non si salva")
    func rejectsOutOfRangeWeekday() {
        // Il vincolo `price_lists_giorni_validi` lo rifiuterebbe comunque: qui si
        // evita solo il viaggio fino al server per sentirsi dire di no.
        #expect(ListiniView.validate(listino(weekdays: [1, 8])) == .giorniVuoti)
    }

    @Test("Una fascia a cavallo di mezzanotte è valida, non è un errore di battitura")
    func acceptsOvernightWindow() {
        #expect(ListiniView.validate(listino(from: "22:00:00", to: "02:00:00")) == nil)
    }

    @Test("Un listino completo passa")
    func acceptsComplete() {
        #expect(ListiniView.validate(listino(from: "12:00:00", to: "15:00:00",
                                             weekdays: [1, 2, 3, 4, 5])) == nil)
    }

    @Test("La descrizione dice a colpo d'occhio quando vale un listino")
    func describesWhenItApplies() {
        #expect(ListiniView.descrizione(listino(name: "Sempre")) == "sempre")
        #expect(ListiniView.descrizione(listino(from: "12:00:00", to: "15:00:00"))
                == "12:00-15:00")
        #expect(ListiniView.descrizione(
            PriceList(id: UUID(), name: "Delivery", channel: .delivery))
                == "delivery")
        #expect(ListiniView.descrizione(listino(weekdays: [1, 2])) == "lun mar")
    }
}
