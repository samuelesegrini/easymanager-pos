import Foundation
import Testing
import EMCore
import EMCoreDomain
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
        #expect(MenuEditorModel.validate(draft) == .nomeMancante)
    }

    @Test("Un prezzo negativo non è salvabile")
    func rejectsNegativePrice() {
        var draft = MenuItemInput.sample
        draft.priceCents = -1
        #expect(MenuEditorModel.validate(draft) == .prezzoNonValido)
    }

    @Test("Una variante che porta il prezzo sotto zero non è salvabile")
    func rejectsVariantBelowZero() {
        var draft = MenuItemInput.sample
        draft.priceCents = 100
        draft.variants = [.init(name: "Sconto", priceDeltaCents: -200)]
        #expect(MenuEditorModel.validate(draft) == .variantePortaSottoZero)
    }

    @Test("Una variante senza nome non è salvabile")
    func rejectsUnnamedVariant() {
        var draft = MenuItemInput.sample
        // «Aggiungi variante» ne crea una vuota: salvarla così stamperebbe una
        // riga cieca sulla comanda di cucina.
        draft.variants = [.init(name: " ", priceDeltaCents: 0)]
        #expect(MenuEditorModel.validate(draft) == .varianteSenzaNome)
    }

    @Test("Un gruppo che non si può soddisfare non è salvabile")
    func rejectsUnsatisfiableGroup() {
        var draft = MenuItemInput.sample
        draft.variants = [.init(name: "Al sangue", priceDeltaCents: 0, group: "Cottura")]
        draft.variantGroups = [.init(name: "Cottura")]
        #expect(MenuEditorModel.validate(draft) == nil)
        draft.variantGroups = [.init(name: "Cottura", minChoices: 2, maxChoices: 2)]
        #expect(MenuEditorModel.validate(draft) == .gruppoSenzaScelte("Cottura"))
        draft.variantGroups = [.init(name: "Cottura"), .init(name: "Contorno", minChoices: 0)]
        #expect(MenuEditorModel.validate(draft) == .gruppoSenzaScelte("Contorno"))
    }

    @Test("Con i gruppi due varianti omonime non si distinguono")
    func rejectsHomonymsWithGroups() {
        var draft = MenuItemInput.sample
        draft.variants = [.init(name: "Media", priceDeltaCents: 0, group: "Cottura"),
                          .init(name: "Media ", priceDeltaCents: 0)]
        #expect(MenuEditorModel.validate(draft) == nil)
        draft.variantGroups = [.init(name: "Cottura")]
        #expect(MenuEditorModel.validate(draft) == .variantiOmonime)
    }

    @Test("Rinominare un gruppo porta con sé le varianti, eliminarlo le libera")
    @MainActor func groupsAndVariantsStayTogether() {
        var draft = MenuItemInput.sample
        draft.variants = [.init(name: "Media", priceDeltaCents: 0, group: "Cotura"),
                          .init(name: "Senza sale", priceDeltaCents: 0)]
        draft.variantGroups = [.init(name: "Cotura")]
        let model = MenuEditorModel(menu: MenuDoppio(), draft: draft)

        model.aggiungiGruppo("Contorno")
        model.rinominaGruppo("Cotura", in: "Contorno")
        #expect(model.avviso != nil)
        #expect(model.draft.variantGroups.map(\.name) == ["Cotura", "Contorno"])

        model.rinominaGruppo("Cotura", in: " Cottura ")
        #expect(model.avviso == nil)
        #expect(model.draft.variants.map(\.group) == ["Cottura", nil])

        model.eliminaGruppo("Cottura")
        #expect(model.draft.variants.map(\.group) == [nil, nil])
        #expect(model.draft.variantGroups.map(\.name) == ["Contorno"])
    }

    @Test("Un piatto completo passa")
    func acceptsValid() {
        #expect(MenuEditorModel.validate(.sample) == nil)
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

/// Il salvataggio di un piatto, guidato senza schermata.
///
/// La validazione era già pura e testata; quel che le sta intorno — non chiamare
/// il server per una bozza già rifiutata, non chiudere la scheda quando il
/// piatto non è stato scritto — viveva dentro `MenuEditorView`.
@MainActor
@Suite("Flusso scheda piatto")
struct MenuEditorModelTests {
    private func bozza(nome: String = "Margherita", id: UUID? = nil) -> MenuItemInput {
        MenuItemInput(
            id: id, categoryId: UUID(), name: nome, priceCents: 800, vatRate: 10,
            department: "cucina", variants: [], allergens: [], sort: 0
        )
    }

    @Test("Una bozza invalida non arriva al server e la scheda resta aperta")
    func anInvalidDraftNeverReachesTheServer() async {
        let store = MenuDoppio()
        let model = MenuEditorModel(menu: store, draft: bozza(nome: " "))

        await model.salva()

        #expect(store.piattiSalvati.isEmpty)
        #expect(!model.chiusa)
        #expect(model.avviso?.contains("nome") == true)
    }

    @Test("Un piatto valido si scrive e la scheda si chiude")
    func aValidItemIsWrittenAndTheSheetCloses() async {
        let store = MenuDoppio()
        let model = MenuEditorModel(menu: store, draft: bozza())

        await model.salva()

        #expect(store.piattiSalvati.count == 1)
        #expect(model.chiusa)
        #expect(!model.inCorso)
    }

    @Test("Un rifiuto del server non è «prezzo non valido», ed è il permesso")
    func aServerRefusalIsAboutPermission() async {
        let store = MenuDoppio()
        store.scritturaRifiutata = .rejected("42501")
        let model = MenuEditorModel(menu: store, draft: bozza())

        await model.salva()

        #expect(!model.chiusa)
        #expect(model.avviso?.contains("admin") == true)
    }

    @Test("Un piatto mai salvato non si cancella")
    func anUnsavedItemIsNotDeleted() async {
        let store = MenuDoppio()
        let model = MenuEditorModel(menu: store, draft: bozza())

        await model.elimina()

        #expect(store.piattiEliminati.isEmpty)
        #expect(!model.chiusa)
    }

    @Test("Un piatto già battuto non si cancella: si segnala esaurito")
    func anItemAlreadySoldIsMarkedSoldOutInstead() async {
        let id = UUID()
        let store = MenuDoppio()
        store.scritturaRifiutata = .rejected("23503")
        let model = MenuEditorModel(menu: store, draft: bozza(id: id))

        await model.elimina()

        #expect(!model.chiusa)
        #expect(model.avviso?.contains("esaurito") == true)
    }
}
