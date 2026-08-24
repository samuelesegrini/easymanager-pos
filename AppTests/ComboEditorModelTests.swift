import Testing
import Foundation
import EMCore
import EMCoreDomain
@testable import EasyManager

/// La validazione dell'editor dei menù composti, senza montare la view.
@Suite("Editor menù composti")
struct ComboEditorViewTests {
    private func gruppo(name: String = "Primo", min: Int = 1, max: Int = 1) -> ComboGroup {
        ComboGroup(id: UUID(), menuItemId: UUID(), name: name,
                   minChoices: min, maxChoices: max)
    }

    @Test("Un gruppo senza nome non si salva")
    func rejectsEmptyName() {
        #expect(ComboEditorModel.validate(gruppo(name: " ")) == .nomeMancante)
    }

    @Test("Un massimo sotto il minimo non si salva: non sarebbe sceglibile")
    func rejectsImpossibleCardinality() {
        #expect(ComboEditorModel.validate(gruppo(min: 3, max: 1)) == .cardinalitaImpossibile)
    }

    @Test("Un massimo di zero non si salva")
    func rejectsZeroMax() {
        #expect(ComboEditorModel.validate(gruppo(min: 0, max: 0)) == .cardinalitaImpossibile)
    }

    @Test("Il menù fisso — una scelta obbligatoria — è valido")
    func acceptsFixedMenu() {
        #expect(ComboEditorModel.validate(gruppo(min: 1, max: 1)) == nil)
    }

    @Test("Il poke — da uno a cinque ingredienti — è valido")
    func acceptsPoke() {
        #expect(ComboEditorModel.validate(gruppo(name: "Ingredienti", min: 1, max: 5)) == nil)
    }

    @Test("Un gruppo facoltativo, minimo zero, è valido")
    func acceptsOptionalGroup() {
        #expect(ComboEditorModel.validate(gruppo(name: "Extra", min: 0, max: 3)) == nil)
    }

    @Test("La validazione dice le stesse cose del vincolo sul database")
    func mirrorsTheDatabaseConstraint() {
        // `combo_groups_cardinalita`: max >= min AND max > 0. Se le due regole
        // divergessero, l'editor accetterebbe qualcosa che il server rifiuta.
        for min in 0...3 {
            for max in 0...3 {
                let ammesso = max >= min && max > 0
                #expect((ComboEditorModel.validate(gruppo(min: min, max: max)) == nil) == ammesso)
            }
        }
    }
}
