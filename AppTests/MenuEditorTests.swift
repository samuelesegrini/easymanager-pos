import Foundation
import Testing
import EMCore
import EMCheckout
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EasyManager

/// La logica dell'editor di menù senza montare la view: la validazione di un
/// piatto, la conversione euro↔centesimi del campo prezzo e le aliquote IVA
/// offerte dal picker.
@Suite("Editor menù")
struct MenuEditorTests {
    @Test("Un piatto senza nome non è salvabile")
    func rejectsEmptyName() {
        var draft = MenuItemInput.sample
        draft.name = "   "
        #expect(MenuEditorView.validate(draft) == .nomeMancante)
    }

    @Test("Un prezzo negativo non è salvabile")
    func rejectsNegativePrice() {
        var draft = MenuItemInput.sample
        draft.priceCents = -1
        #expect(MenuEditorView.validate(draft) == .prezzoNonValido)
    }

    @Test("Una variante che porta il prezzo sotto zero non è salvabile")
    func rejectsVariantBelowZero() {
        var draft = MenuItemInput.sample
        draft.priceCents = 100
        draft.variants = [.init(name: "Sconto", priceDeltaCents: -200)]
        #expect(MenuEditorView.validate(draft) == .variantePortaSottoZero)
    }

    @Test("Una variante senza nome non è salvabile")
    func rejectsUnnamedVariant() {
        var draft = MenuItemInput.sample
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

    // Il verso euro→centesimi era `MenuEditorView.centesimi(daEuro:)`; il Piano 9
    // l'ha spostato in `Money(euro:)`, dove serve anche al coperto e agli
    // override di riga, ma questi test erano rimasti puntati sul vecchio nome.
    // Nessuno se n'era accorto perché `verify.sh` compilava l'app senza mai
    // eseguirne i test; ora li esegue, e un errore qui ferma lo script.
    // Le asserzioni restano identiche: cambia solo chi interrogano.
    @Test("L'utente digita euro, il modello conserva centesimi interi")
    func euroRoundTrip() {
        #expect(Money(euro: 12.50).cents == 1250)
        #expect(Money(euro: 0.05).cents == 5)
        #expect(Money(euro: 0).cents == 0)
        #expect(Money(euro: -1.20).cents == -120)
        #expect(MenuEditorView.euro(daCentesimi: 1250) == 12.50)
        #expect(MenuEditorView.euro(daCentesimi: 5) == 0.05)
        #expect(MenuEditorView.euro(daCentesimi: -120) == -1.20)
    }

    @Test("Il terzo decimale digitato per sbaglio si arrotonda al centesimo")
    func euroRoundsToCent() {
        #expect(Money(euro: 10.005).cents == 1001)
        #expect(Money(euro: 10.004).cents == 1000)
    }
}

extension MenuItemInput {
    /// Una bozza valida, da sporcare campo per campo nei test.
    /// (Gemella di quella in `EMCoreTests`: i due bundle di test non si vedono.)
    static var sample: MenuItemInput {
        MenuItemInput(id: nil, categoryId: UUID(), name: "Piatto",
                      priceCents: 1000, vatRate: 10.0, department: "cucina",
                      variants: [], allergens: [], sort: 0)
    }
}
