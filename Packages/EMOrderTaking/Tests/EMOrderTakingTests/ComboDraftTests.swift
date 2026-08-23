import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking

/// Il menù composto in bozza: il prezzo lo fa il contenitore più i supplementi,
/// e due composizioni diverse restano due righe diverse.
@Suite("Menù composto in bozza")
@MainActor
struct ComboDraftTests {
    private func menu(_ cents: Int) -> MenuItem {
        MenuItem(id: UUID(), categoryId: UUID(), name: "Menu di lavoro",
                 priceCents: cents, vatRate: 10, department: "cucina",
                 variants: [], allergens: [], soldOut: false, sort: 0)
    }

    @Test("Il prezzo in bozza è contenitore più supplementi")
    func priceIncludesDeltas() {
        let draft = OrderDraft()
        let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
        #expect(draft.add(menu(1200), quantity: 1, choices: [scelta], deltaCents: 200))
        #expect(draft.total == Money(cents: 1400))
    }

    @Test("Due menù con scelte diverse non si fondono in una riga sola")
    func differentChoicesDoNotMerge() {
        // Fonderli darebbe alla cucina un menù con due primi e all'altro nessuno.
        let draft = OrderDraft()
        let piatto = menu(1200)
        let gruppo = UUID()
        _ = draft.add(piatto, choices: [ComboChoice(groupId: gruppo, menuItemId: UUID())])
        _ = draft.add(piatto, choices: [ComboChoice(groupId: gruppo, menuItemId: UUID())])
        #expect(draft.items.count == 2)
    }

    @Test("Due menù con la STESSA scelta si fondono, come ogni riga identica")
    func sameChoicesMerge() {
        let draft = OrderDraft()
        let piatto = menu(1200)
        let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
        _ = draft.add(piatto, choices: [scelta], deltaCents: 200)
        _ = draft.add(piatto, choices: [scelta], deltaCents: 200)
        #expect(draft.items.count == 1)
        #expect(draft.items.first?.quantity == 2)
        #expect(draft.total == Money(cents: 2800))
    }

    @Test("Un piatto senza scelte resta quello di prima")
    func plainDishUnchanged() {
        let draft = OrderDraft()
        #expect(draft.add(menu(1200)))
        #expect(draft.total == Money(cents: 1200))
        #expect(draft.items.first?.choices.isEmpty == true)
    }

    @Test("Le scelte arrivano al server dentro la riga")
    func choicesTravelToTheServer() throws {
        let draft = OrderDraft()
        let scelta = ComboChoice(groupId: UUID(), menuItemId: UUID())
        _ = draft.add(menu(1200), choices: [scelta], deltaCents: 0)
        let batch = try draft.beginSubmission(tableId: UUID())
        #expect(batch.newLines.first?.choices == [scelta])
    }
}
