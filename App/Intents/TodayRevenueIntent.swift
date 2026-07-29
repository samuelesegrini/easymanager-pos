import Foundation
import AppIntents
import EMCore
import EMHardwareKit

/// La frase con l'incasso di oggi, centesimi → euro con la formattazione di sala
/// (``Money``, virgola decimale). È l'unica logica dell'intent: il resto è I/O.
func revenueSummary(cents: Int, locale: Locale = .current) -> String {
    String(localized: "Incasso di oggi: € \(Money(cents: cents).formatted()).", locale: locale)
}

/// «Ehi Siri, quanto ho incassato oggi?» — legge l'incasso di giornata e risponde.
///
/// Sola lettura: chiama l'RPC `revenue_today` con la sessione Supabase già
/// persistita. Conta solo gli ordini chiusi (incassati), non i tavoli ancora aperti.
struct TodayRevenueIntent: AppIntent {
    static let title: LocalizedStringResource = "Incasso di oggi"
    static let description = IntentDescription(
        "Dice quanto si è incassato oggi.",
        categoryName: "Cassa"
    )

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let cents = try await OrderRepository(client: SupabaseConfig.makeClient()).todayRevenueCents()
        return .result(dialog: IntentDialog(stringLiteral: revenueSummary(cents: cents)))
    }
}

