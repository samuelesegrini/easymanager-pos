import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Il filtro (categoria, prezzo, allergeni, esauriti) e il riassunto vocale sono
/// la logica pura della ricerca menù; l'interpretazione della frase vive nel
/// modello on-device, che qui non si esercita.
@Suite struct MenuSearchTests {
    private let items = MenuItem.previewList          // Bruschetta, Tagliere, Carbonara, Gnocchi(esaurito)
    private let cats = MenuCategory.previewList       // Antipasti, Primi

    @Test func categoryPriceAndAllergen() {
        let c = MenuSearchCriteria(category: "Antipasti", maxPriceEuros: 10, excludeAllergens: ["latte"])
        // Bruschetta (600, glutine) resta; Tagliere (1400, latte) cade per prezzo e allergene.
        #expect(MenuSearch.filter(items, categories: cats, by: c).map(\.name) == ["Bruschetta"])
    }

    @Test func emptyCriteriaExcludesOnlySoldOut() {
        let c = MenuSearchCriteria(category: "", maxPriceEuros: 0, excludeAllergens: [])
        // Tutto tranne gli Gnocchi esauriti.
        #expect(MenuSearch.filter(items, categories: cats, by: c).map(\.name)
                == ["Bruschetta", "Tagliere misto", "Carbonara"])
    }

    @Test func excludingGlutenLeavesNoAvailablePrimi() {
        let c = MenuSearchCriteria(category: "Primi", maxPriceEuros: 0, excludeAllergens: ["glutine"])
        // Carbonara ha glutine; gli Gnocchi sono esauriti → niente.
        #expect(MenuSearch.filter(items, categories: cats, by: c).isEmpty)
    }

    @Test func summaryHandlesNoneOneMany() {
        #expect(menuSearchSummary(query: "pizza", results: []) == "Nessun piatto trovato per «pizza».")
        #expect(menuSearchSummary(query: "x", results: [items[0]]) == "Ho trovato: Bruschetta.")
        #expect(menuSearchSummary(query: "x", results: Array(items[0...2]))
                == "Ho trovato 3 piatti: Bruschetta, Tagliere misto, Carbonara.")
    }
}
