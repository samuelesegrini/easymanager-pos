import Foundation
import AppIntents
import EMCore

/// La conferma vocale dopo aver aggiornato la disponibilità di un piatto.
/// Pura e sincrona perché è l'unica logica che vale la pena testare.
func soldOutConfirmation(item: String, soldOut: Bool, locale: Locale = .current) -> String {
    soldOut
        ? String(localized: "Segnato «\(item)» come esaurito.", locale: locale)
        : String(localized: "«\(item)» è di nuovo disponibile.", locale: locale)
}

/// Filtra i piatti per nome (contiene, senza distinzione di maiuscole), per la
/// risoluzione vocale «segna esaurito la carbonara». Query vuota → tutti.
func filterMenuItems(_ items: [MenuItemEntity], matching query: String) -> [MenuItemEntity] {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { return items }
    return items.filter { $0.name.localizedCaseInsensitiveContains(q) }
}

/// Un piatto del menù esposto a Siri e alle Scorciatoie come entità selezionabile.
///
/// Copia solo id e nome dal ``MenuItem`` di `EMCore`: basta per farlo scegliere a
/// voce o dall'elenco, senza trascinarsi dietro prezzo, varianti e allergeni.
struct MenuItemEntity: AppEntity, Identifiable {
    let id: UUID
    let name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Piatto"
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    static let defaultQuery = MenuItemQuery()
}

/// Risolve i ``MenuItemEntity`` per Siri: per id (una scelta già fatta), per testo
/// («la carbonara») e come elenco di suggerimenti. Legge il menù dalla stessa
/// sessione Supabase dell'app.
struct MenuItemQuery: EntityQuery, EntityStringQuery {
    private func all() async throws -> [MenuItemEntity] {
        try await MenuRepository(client: SupabaseConfig.makeClient())
            .items()
            .map { MenuItemEntity(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [UUID]) async throws -> [MenuItemEntity] {
        let ids = Set(identifiers)
        return try await all().filter { ids.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [MenuItemEntity] {
        filterMenuItems(try await all(), matching: string)
    }

    func suggestedEntities() async throws -> [MenuItemEntity] {
        try await all()
    }
}

/// «Ehi Siri, segna esaurito la carbonara» — segna un piatto come esaurito (o di
/// nuovo disponibile) senza aprire l'app.
///
/// Azione reversibile e a basso rischio: usa lo stesso `set_sold_out` della
/// schermata menù, così esaurito in voce e in sala restano una cosa sola.
struct MarkSoldOutIntent: AppIntent {
    static let title: LocalizedStringResource = "Segna piatto esaurito"
    static let description = IntentDescription(
        "Segna un piatto come esaurito o di nuovo disponibile.",
        categoryName: "Menù"
    )

    @Parameter(title: "Piatto") var item: MenuItemEntity
    @Parameter(title: "Esaurito", default: true) var soldOut: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Segna \(\.$item) come esaurito: \(\.$soldOut)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await MenuRepository(client: SupabaseConfig.makeClient())
            .setSoldOut(itemId: item.id, soldOut)
        return .result(dialog: IntentDialog(stringLiteral: soldOutConfirmation(item: item.name, soldOut: soldOut)))
    }
}
