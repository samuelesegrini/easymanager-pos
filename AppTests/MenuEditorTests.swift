import Foundation
import Testing
import EMCore
import EMCheckout
@testable import EasyManager

/// La logica dell'editor di menù senza montare la view: la validazione di un
/// piatto, la conversione euro↔centesimi del campo prezzo e le aliquote IVA
/// offerte dal picker.
@Suite("Editor menù")
struct MenuEditorTests {
    @Test("Un piatto senza nome non è salvabile")
    func rejectsEmptyName() {
        var draft = MenuItemDraft.sample
        draft.name = "   "
        #expect(MenuEditorView.validate(draft) == .nomeMancante)
    }

    @Test("Un prezzo negativo non è salvabile")
    func rejectsNegativePrice() {
        var draft = MenuItemDraft.sample
        draft.priceCents = -1
        #expect(MenuEditorView.validate(draft) == .prezzoNonValido)
    }

    @Test("Una variante che porta il prezzo sotto zero non è salvabile")
    func rejectsVariantBelowZero() {
        var draft = MenuItemDraft.sample
        draft.priceCents = 100
        draft.variants = [.init(name: "Sconto", priceDeltaCents: -200)]
        #expect(MenuEditorView.validate(draft) == .variantePortaSottoZero)
    }

    @Test("Una variante senza nome non è salvabile")
    func rejectsUnnamedVariant() {
        var draft = MenuItemDraft.sample
        // «Aggiungi variante» ne crea una vuota: salvarla così stamperebbe una
        // riga cieca sulla comanda di cucina.
        draft.variants = [.init(name: " ", priceDeltaCents: 0)]
        #expect(MenuEditorView.validate(draft) == .varianteSenzaNome)
    }

    @Test("Un piatto completo passa")
    func acceptsValid() {
        #expect(MenuEditorView.validate(.sample) == nil)
    }

    // MARK: IVA

    /// `menu_items.vat_rate` è `numeric(4,2)` e contiene la **percentuale**
    /// (`10.00`, non `0.10`). Se il picker offrisse frazioni,
    /// ``fiscalDepartment(forVat:)`` cadrebbe sul default per tutte e tre le
    /// aliquote e lo scontrino uscirebbe con il reparto sbagliato.
    @Test("Le aliquote del picker sono percentuali, non frazioni")
    func vatRatesArepercentages() {
        #expect(MenuEditorView.aliquoteIVA == [4, 10, 22])
        #expect(MenuEditorView.aliquoteIVA.map { fiscalDepartment(forVat: $0) } == [1, 2, 3])
    }

    // MARK: prezzo in euro, modello in centesimi

    @Test("L'utente digita euro, il modello conserva centesimi interi")
    func euroRoundTrip() {
        #expect(MenuEditorView.centesimi(daEuro: 12.50) == 1250)
        #expect(MenuEditorView.centesimi(daEuro: 0.05) == 5)
        #expect(MenuEditorView.centesimi(daEuro: 0) == 0)
        #expect(MenuEditorView.centesimi(daEuro: -1.20) == -120)
        #expect(MenuEditorView.euro(daCentesimi: 1250) == 12.50)
        #expect(MenuEditorView.euro(daCentesimi: 5) == 0.05)
        #expect(MenuEditorView.euro(daCentesimi: -120) == -1.20)
    }

    @Test("Il terzo decimale digitato per sbaglio si arrotonda al centesimo")
    func euroRoundsToCent() {
        #expect(MenuEditorView.centesimi(daEuro: 10.005) == 1001)
        #expect(MenuEditorView.centesimi(daEuro: 10.004) == 1000)
    }
}

extension MenuItemDraft {
    /// Una bozza valida, da sporcare campo per campo nei test.
    /// (Gemella di quella in `EMCoreTests`: i due bundle di test non si vedono.)
    static var sample: MenuItemDraft {
        MenuItemDraft(id: nil, categoryId: UUID(), name: "Piatto",
                      priceCents: 1000, vatRate: 10.0, department: "cucina",
                      variants: [], allergens: [], sort: 0)
    }
}
