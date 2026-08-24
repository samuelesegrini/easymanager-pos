import Foundation
import Testing
@testable import EMOrderTaking
@testable import EMOrderTakingUI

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
