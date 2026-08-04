import Foundation
import AppIntents
import EMCore

/// Riassume i risultati della ricerca per la risposta vocale. Puro e testabile.
func menuSearchSummary(query: String, results: [MenuItem], locale: Locale = .current) -> String {
    guard !results.isEmpty else {
        return String(localized: "Nessun piatto trovato per «\(query)».", locale: locale)
    }
    let names = results.prefix(5).map(\.name).joined(separator: ", ")
    return results.count == 1
        ? String(localized: "Ho trovato: \(names).", locale: locale)
        : String(localized: "Ho trovato \(results.count) piatti: \(names).", locale: locale)
}

/// «Ehi Siri, cerca nel menù primi senza glutine sotto 12 euro» — interpreta la
/// richiesta col modello on-device e risponde coi piatti che combaciano.
///
/// Se Apple Intelligence non è disponibile, ``MenuSearch`` ripiega su una ricerca
/// testuale: l'intent funziona comunque, solo meno "intelligente".
struct SearchMenuIntent: AppIntent {
    static let title: LocalizedStringResource = "Cerca nel menù"
    static let description = IntentDescription(
        "Cerca piatti descrivendoli a parole (categoria, prezzo, allergeni).",
        categoryName: "Menù"
    )

    @Parameter(title: "Cosa cerchi") var query: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let menu = MenuRepository(client: SupabaseConfig.makeClient())
        async let items = menu.items()
        async let categories = menu.categories()
        let results = await MenuSearch.search(query, in: try await items, categories: try await categories)
        return .result(dialog: IntentDialog(stringLiteral: menuSearchSummary(query: query, results: results)))
    }
}
