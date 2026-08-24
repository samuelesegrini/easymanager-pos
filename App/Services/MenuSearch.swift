import Foundation
import EMCore
import EMCoreDomain
import FoundationModels

/// I criteri di ricerca del menù estratti dal linguaggio naturale
/// ("primi senza glutine sotto 12 euro"). Guided generation: il modello
/// on-device riempie questi campi.
///
/// Campi non opzionali con valori sentinella (stringa vuota, `0`) invece di
/// opzionali: più semplici da generare e da filtrare in modo deterministico.
@Generable
struct MenuSearchCriteria {
    @Guide(description: "La categoria citata (per esempio Primi, Antipasti); vuota se non citata.")
    var category: String
    @Guide(description: "Il prezzo massimo in euro interi; 0 se non citato.")
    var maxPriceEuros: Int
    @Guide(description: "Gli allergeni da escludere citati (per esempio glutine, latte); vuoto se nessuno.")
    var excludeAllergens: [String]
}

/// Ricerca nel menù in linguaggio naturale con il modello on-device.
///
/// Il modello interpreta la frase in ``MenuSearchCriteria``; il filtro poi è
/// deterministico e testabile. Se Apple Intelligence non è disponibile (device
/// non compatibile, simulatore), si degrada a una ricerca testuale sul nome —
/// niente errori in faccia al cameriere.
enum MenuSearch {
    /// `true` se il modello on-device è pronto all'uso su questo device.
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// Interpreta la frase in criteri strutturati con guided generation.
    static func interpret(_ query: String) async throws -> MenuSearchCriteria {
        let session = LanguageModelSession()
        let response = try await session.respond(to: query, generating: MenuSearchCriteria.self)
        return response.content
    }

    /// Filtra i piatti secondo i criteri. Puro e deterministico: è la logica testabile.
    ///
    /// Esclude i piatti esauriti (non ordinabili), e rispetta categoria (se citata),
    /// prezzo massimo (se citato) e allergeni da evitare.
    static func filter(_ items: [MenuItem], categories: [MenuCategory],
                       by c: MenuSearchCriteria) -> [MenuItem] {
        let nameById = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        let exclude = Set(c.excludeAllergens.map { $0.lowercased() })
        return items.filter { item in
            guard !item.isSoldOut else { return false }
            if !c.category.isEmpty {
                let name = nameById[item.categoryId] ?? ""
                guard name.localizedCaseInsensitiveContains(c.category) else { return false }
            }
            if c.maxPriceEuros > 0, item.priceCents > c.maxPriceEuros * 100 { return false }
            if !exclude.isEmpty {
                let allergens = Set(item.allergens.map(\.rawValue))
                guard allergens.isDisjoint(with: exclude) else { return false }
            }
            return true
        }
    }

    /// Cerca in linguaggio naturale: interpreta col modello se disponibile,
    /// altrimenti ripiega su una corrispondenza testuale sul nome; poi filtra.
    static func search(_ query: String, in items: [MenuItem],
                       categories: [MenuCategory]) async -> [MenuItem] {
        if isAvailable, let criteria = try? await interpret(query) {
            return filter(items, categories: categories, by: criteria)
        }
        // Fallback senza modello: nome che contiene la query.
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items.filter { !$0.isSoldOut } }
        return items.filter { !$0.isSoldOut && $0.name.localizedCaseInsensitiveContains(q) }
    }
}
