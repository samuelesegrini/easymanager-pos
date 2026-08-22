import Foundation
import AppIntents
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La frase con l'incasso di oggi.
///
/// L'importo passa da ``EMMoney/testo(cents:locale:)``, la stessa regola che
/// scrive i numeri a schermo: se un giorno cambia la valuta o la spaziatura,
/// cambia in un posto e Siri lo dice già giusto.
func revenueSummary(cents: Int, locale: Locale = .current) -> String {
    String(localized: "Incasso di oggi: \(EMMoneyFormat.testo(cents: cents, locale: locale)).",
           locale: locale)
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

