import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Che cosa vede chi prende la comanda di un tavolo già aperto.
@Suite("Tavolo aperto")
@MainActor
struct TavoloApertoTests {
    private let ordinati = PreviewRegisterData(lines: [EMCoreDomain.OrderLine(
        id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: "Crostini", unitPriceCents: 800,
        department: "cucina", vatRate: 10, quantity: 2, variants: [], note: nil, course: 1,
        status: .pronta, createdAt: Date(timeIntervalSince1970: 0))])

    @Test("Allergie e abitudini di chi è seduto si leggono subito")
    func ospiti() async {
        let servizio = PreviewServizioData(seduti: [
            SeatedGuest(customerName: "Ada", note: "torta", tags: ["abituale"], allergies: "noci", visits: 3),
            SeatedGuest(customerName: "Rossi"),
        ])
        let model = TavoloApertoModel(register: ordinati, servizio: servizio)
        await model.carica(ordine: UUID())
        #expect(model.allergie?.contains("Ada: noci") == true)
        #expect(model.chi == "Ada · abituale · già venuto 3 volte · torta\nRossi")
        #expect(model.righe.map(\.itemName) == ["Crostini"])
    }

    @Test("Passando a un tavolo libero non resta niente di quello prima")
    func cambioTavolo() async {
        let servizio = PreviewServizioData(seduti: [SeatedGuest(customerName: "Ada", allergies: "noci")])
        let model = TavoloApertoModel(register: ordinati, servizio: servizio)
        await model.carica(ordine: UUID())
        await model.carica(ordine: nil)
        #expect(model.righe.isEmpty && model.allergie == nil && model.chi == nil)
    }

    @Test("Senza rete la comanda si prende lo stesso")
    func senzaRete() async {
        let model = TavoloApertoModel(
            register: PreviewRegisterData(failure: .unavailable(nil)),
            servizio: PreviewServizioData(failure: .unavailable(nil)))
        await model.carica(ordine: UUID())
        #expect(model.righe.isEmpty && model.chi == nil)
    }
}
