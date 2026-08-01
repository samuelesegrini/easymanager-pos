import Testing
import Foundation
import EMCore
import EMHardwareKit
@testable import EMOrderTaking

/// Il piatto fuori menù, il prezzo concordato, la richiesta strana: la riga si
/// corregge senza passare dalla nota libera, che nel conto non entra.
///
/// Nota sull'API: `OrderDraft` è una classe osservabile, le righe stanno in
/// `items` e il totale non è opzionale. La quantità si cambia con
/// `changeQuantity(_:to:)`, che esisteva già e rimuove la riga a zero.
@Suite("Override di riga")
@MainActor
struct OverrideTests {
    private func piatto(_ cents: Int = 1000) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Tagliata",
                 priceCents: cents, vatRate: 10, department: "cucina",
                 variants: [], allergens: [], soldOut: false, soldOutAt: nil, sort: 0)
    }

    @Test("Il prezzo sovrascritto entra nel totale al posto del listino")
    func overriddenPriceWins() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        #expect(draft.items[0].effectiveUnitPriceCents == 500)
        #expect(draft.total.cents == 500)
    }

    @Test("L'override moltiplica per la quantità come farebbe il listino")
    func overrideRespectsQuantity() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 3)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        #expect(draft.total.cents == 1500)
    }

    @Test("Tolto l'override si torna al prezzo di listino")
    func clearingRestoresCatalogPrice() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        draft.setPriceOverride(draft.items[0].id, cents: nil)
        #expect(draft.total.cents == 1000)
    }

    @Test("Un prezzo negativo viene rifiutato e la riga non cambia")
    func negativeOverrideRejected() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: -1)
        #expect(draft.items[0].priceOverrideCents == nil)
        #expect(draft.total.cents == 1000)
    }

    @Test("Un prezzo a zero è lecito: la cortesia della casa")
    func zeroOverrideAllowed() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 2)
        draft.setPriceOverride(draft.items[0].id, cents: 0)
        #expect(draft.total.cents == 0)
    }

    @Test("Il nome sovrascritto sostituisce quello di listino")
    func nameOverrideWins() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setNameOverride(draft.items[0].id, name: "Tagliata ben cotta")
        #expect(draft.items[0].effectiveName == "Tagliata ben cotta")
    }

    @Test("Un nome fatto di spazi non sovrascrive niente")
    func blankNameIgnored() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setNameOverride(draft.items[0].id, name: "   ")
        #expect(draft.items[0].nameOverride == nil)
        #expect(draft.items[0].effectiveName == "Tagliata")
    }

    @Test("Una riga con prezzo concordato non si fonde con una a listino")
    func overriddenLineDoesNotMerge() {
        let draft = OrderDraft()
        let stesso = piatto()
        draft.add(stesso, quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        draft.add(stesso, quantity: 1)
        #expect(draft.items.count == 2)
        #expect(draft.total.cents == 1500)
    }

    @Test("Gli override viaggiano verso il server insieme alla riga")
    func overridesReachTheWire() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        draft.setNameOverride(draft.items[0].id, name: "Tagliata al sangue")
        let riga = draft.newLines()[0]
        #expect(riga.priceOverrideCents == 500)
        #expect(riga.nameOverride == "Tagliata al sangue")
    }

    @Test("Una riga senza override non manda i due campi al server")
    func plainLineSendsNoOverrides() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        let riga = draft.newLines()[0]
        #expect(riga.priceOverrideCents == nil)
        #expect(riga.nameOverride == nil)
    }

    @Test("La quantità si imposta in un colpo, e a zero la riga sparisce")
    func quantityInOneShot() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.changeQuantity(draft.items[0].id, to: 12)
        #expect(draft.items[0].quantity == 12)
        #expect(draft.total.cents == 12_000)
        draft.changeQuantity(draft.items[0].id, to: 0)
        #expect(draft.items.isEmpty)
    }

    @Test("L'importo digitato diventa centesimi, con la virgola o col punto")
    func parsesTypedAmount() {
        #expect(OrderTakingView.centesimi(da: "5") == 500)
        #expect(OrderTakingView.centesimi(da: "5,50") == 550)
        #expect(OrderTakingView.centesimi(da: "5.50") == 550)
        #expect(OrderTakingView.centesimi(da: "0") == 0)
        #expect(OrderTakingView.centesimi(da: "12,05") == 1205)
    }

    @Test("Un importo che non si legge non diventa un prezzo per sbaglio")
    func rejectsUnparsableAmount() {
        #expect(OrderTakingView.centesimi(da: "abc") == nil)
        #expect(OrderTakingView.centesimi(da: "-3") == nil)
        #expect(OrderTakingView.centesimi(da: "") == nil)
    }

    @Test("Il terzo decimale non inventa centesimi dal nulla")
    func roundsThirdDecimal() {
        // 5,555 € non è un prezzo che esiste su uno scontrino: si arrotonda,
        // non si tronca in silenzio verso il basso.
        #expect(OrderTakingView.centesimi(da: "5,555") == 556)
    }

    @Test("Cambiare quantità dopo l'override usa il prezzo concordato")
    func quantityAfterOverrideUsesOverride() {
        let draft = OrderDraft()
        draft.add(piatto(), quantity: 1)
        draft.setPriceOverride(draft.items[0].id, cents: 500)
        draft.changeQuantity(draft.items[0].id, to: 4)
        #expect(draft.total.cents == 2000)
    }
}
