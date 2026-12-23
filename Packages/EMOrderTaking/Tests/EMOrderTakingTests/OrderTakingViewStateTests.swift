import Foundation
import Testing
@testable import EMOrderTaking
@testable import EMOrderTakingUI
import EMDesignSystem

private let antipasti = MenuCategory(id: UUID(), name: "Antipasti", sort: 0)
private let primi = MenuCategory(id: UUID(), name: "Primi", sort: 1)

@Test func categorySelectionLoadsFirstCategoryAfterInitialEmptyState() {
    #expect(OrderTakingViewState.reconciledCategorySelection(nil, categories: []) == nil)
    #expect(OrderTakingViewState.reconciledCategorySelection(
        nil, categories: [antipasti, primi]
    ) == antipasti.id)
}

@Test func categorySelectionReplacesRemovedCategory() {
    #expect(OrderTakingViewState.reconciledCategorySelection(
        antipasti.id, categories: [primi]
    ) == primi.id)
}

@Test func categorySelectionPreservesStillAvailableCategory() {
    #expect(OrderTakingViewState.reconciledCategorySelection(
        primi.id, categories: [antipasti, primi]
    ) == primi.id)
}

@Test func categorySelectionClearsWhenCategoriesAreEmpty() {
    #expect(OrderTakingViewState.reconciledCategorySelection(
        antipasti.id, categories: []
    ) == nil)
}

@Test func variantsWithSameNameAndDifferentPricesRemainIndependentlySelected() {
    let standard = MenuItem.Variant(name: "Aggiunta", priceDeltaCents: 100)
    let premium = MenuItem.Variant(name: "Aggiunta", priceDeltaCents: 200)

    var selection = Set<MenuItem.Variant>()
    selection = OrderTakingViewState.setting(standard, selected: true, in: selection)
    selection = OrderTakingViewState.setting(premium, selected: true, in: selection)

    #expect(selection == [standard, premium])
}

@Test func variantDeltaFormattingUsesOneCorrectSign() {
    #expect(OrderTakingViewState.formattedVariantDelta(0) == "0,00")
    #expect(OrderTakingViewState.formattedVariantDelta(125) == "+1,25")
    #expect(OrderTakingViewState.formattedVariantDelta(-125) == "-1,25")
}

@Test func sendingStateAnnouncesProgressAndDisablesDraftInteractions() {
    #expect(OrderTakingViewState.sendingAnnouncement == "Invio comanda in corso")
    #expect(OrderTakingViewState.allowsDraftInteraction(isSending: false))
    #expect(!OrderTakingViewState.allowsDraftInteraction(isSending: true))
}

private let rare = MenuItem.Variant(name: "Al sangue", priceDeltaCents: 0, group: "Cottura")
private let medium = MenuItem.Variant(name: "Media", priceDeltaCents: 0, group: "Cottura")
private let noSalt = MenuItem.Variant(name: "Senza sale", priceDeltaCents: 0)

@Test func choosingOneReplacesThePreviousChoiceAndKeepsFreeVariants() {
    let group = MenuItem.VariantGroup(name: "Cottura")
    let selection = OrderTakingViewState.toggling(medium, in: group, selection: [rare, noSalt])
    #expect(selection == [medium, noSalt])
    #expect(OrderTakingViewState.toggling(medium, in: group, selection: selection) == [noSalt])
}

@Test func aFullGroupAsksToFreeAPlaceFirst() {
    let group = MenuItem.VariantGroup(name: "Cottura", minChoices: 0, maxChoices: 2)
    let third = MenuItem.Variant(name: "Ben cotta", priceDeltaCents: 0, group: "Cottura")
    #expect(OrderTakingViewState.toggling(third, in: group, selection: [rare]) == [rare, third])
    #expect(OrderTakingViewState.toggling(third, in: group, selection: [rare, medium])
        == [rare, medium])
}

private func inviata(
    _ name: String, course: Int = 1, at seconds: TimeInterval = 0, parent: UUID? = nil,
    status: OrderLineStatus = .inviata, held: Bool = false
) -> OrderLine {
    OrderLine(
        id: UUID(), orderId: UUID(), menuItemId: UUID(), itemName: name, unitPriceCents: 1_000,
        department: "cucina", vatRate: 10, quantity: 1, variants: [], note: nil, course: course,
        status: status, createdAt: Date(timeIntervalSince1970: seconds), parentLineId: parent,
        isHeld: held)
}

@Test func sentLinesFollowTheCoursesAndKeepTheirChoices() {
    let menu = inviata("Menù degustazione", at: 10)
    let sent = OrderTakingViewState.sentLines([
        inviata("Tagliata", course: 2, at: 5), menu,
        inviata("Crostini", at: 1), inviata("Risotto", at: 10, parent: menu.id),
    ])
    #expect(sent.map(\.line.itemName) == ["Crostini", "Menù degustazione", "Tagliata"])
    #expect(sent[1].choices.map(\.itemName) == ["Risotto"])
}

@Test func aHeldLineIsNotInTheKitchenYet() {
    let held = OrderTakingViewState.progress(of: inviata("Tagliata", held: true))
    #expect(held.role == .programmato)
    #expect(OrderTakingViewState.progress(of: inviata("Tagliata")).role == .corso)
    #expect(OrderTakingViewState.progress(of: inviata("Tagliata", status: .pronta)).role == .richiamo)
}
