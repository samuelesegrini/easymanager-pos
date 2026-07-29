import Foundation
import AppIntents
import WidgetKit
import EMCore

/// Riassume in una frase quanti tavoli sono liberi, per la risposta vocale di Siri
/// e per lo snippet delle Scorciatoie. Estratto qui, puro e sincrono, perché è la
/// logica che vale la pena testare: il resto dell'intent è solo I/O.
///
/// Regole: nessun tavolo → lo dice; tutti occupati → lo dice; altrimenti conta i
/// liberi sul totale e somma i posti, con singolare/plurale corretti.
func tableAvailabilitySummary(_ statuses: [TableStatus], locale: Locale = .current) -> String {
    guard !statuses.isEmpty else { return String(localized: "Nessun tavolo configurato.", locale: locale) }
    let free = statuses.filter { !$0.occupied }
    guard !free.isEmpty else { return String(localized: "Nessun tavolo libero: sono tutti occupati.", locale: locale) }
    let seats = free.reduce(0) { $0 + $1.seats }
    // Singolare e plurale li decide il catalogo (`Localizable.xcstrings`), non
    // il codice: ogni lingua ha le sue regole, e qui ne bastavano due.
    return String(localized: "\(free.count) tavoli liberi su \(statuses.count) (\(seats) posti).", locale: locale)
}

/// «Ehi Siri, quanti tavoli liberi?» — legge lo stato dei tavoli e risponde a voce.
///
/// Sola lettura: interroga la stessa vista `table_status` che usa la sala, tramite
/// la sessione Supabase già persistita. Se la postazione non è ancora accreditata,
/// la query fallisce e il sistema mostra l'errore: non finge un risultato.
struct TableAvailabilityIntent: AppIntent {
    static let title: LocalizedStringResource = "Tavoli liberi"
    static let description = IntentDescription(
        "Dice quanti tavoli sono liberi in sala.",
        categoryName: "Sala"
    )

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let statuses = try await TableRepository(client: SupabaseConfig.makeClient()).tableStatus()
        // Pubblica l'istantanea per il widget: così «tavoli liberi» via Siri lo aggiorna.
        SalaSnapshotStore.write(SalaSnapshotStore.snapshot(from: statuses, now: Date()))
        WidgetCenter.shared.reloadTimelines(ofKind: "SalaWidget")
        return .result(dialog: IntentDialog(stringLiteral: tableAvailabilitySummary(statuses)))
    }
}
