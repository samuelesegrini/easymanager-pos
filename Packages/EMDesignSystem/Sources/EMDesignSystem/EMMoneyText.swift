// Packages/EMDesignSystem/Sources/EMDesignSystem/EMMoneyText.swift
import SwiftUI

/// Come si scrivono i soldi.
///
/// Prende **centesimi interi** e non un `Money`: `Money` vive in `EMHardwareKit`,
/// e farlo entrare qui trascinerebbe l'hardware dentro il design system. Il
/// valore resta esatto perché la conversione passa da `Decimal`, mai da `Double`.
public enum EMMoney {
    /// La valuta del locale. Un posto solo, per il giorno che non fosse l'euro.
    public static let currencyCode = "EUR"

    /// L'importo come va mostrato, simbolo compreso.
    ///
    /// Il formato lo decide il sistema: in italiano `"12,50 €"`, altrove il
    /// simbolo sta davanti e il separatore è un punto. Scriverlo a mano — come
    /// facevano diciassette punti dell'app — significa sbagliarlo appena la
    /// lingua cambia, e far leggere a VoiceOver un numero senza unità.
    public static func testo(cents: Int, locale: Locale = .current) -> String {
        (Decimal(cents) / 100).formatted(
            .currency(code: currencyCode).locale(locale))
    }
}

/// Un importo a schermo: formattato, incolonnabile, e leggibile da VoiceOver
/// come una somma di denaro invece che come un numero.
public struct EMMoneyText: View {
    /// Quanto pesa questo importo nella schermata.
    public enum Stile: Sendable {
        /// Una riga qualsiasi.
        case normale
        /// Il totale: è il numero che si cerca guardando lo scontrino.
        case totale
    }

    private let cents: Int
    private let stile: Stile
    @Environment(\.locale) private var locale

    public init(cents: Int, stile: Stile = .normale) {
        self.cents = cents
        self.stile = stile
    }

    public var body: some View {
        Text(EMMoney.testo(cents: cents, locale: locale))
            .font(stile == .totale ? .title3.bold() : .body)
            .monospacedDigit()
            .foregroundStyle(cents < 0 ? AnyShapeStyle(EMPalette.accento(.urgenza))
                                       : AnyShapeStyle(.primary))
    }
}

#if DEBUG
#Preview("Importi", traits: .sizeThatFitsLayout) {
    VStack(alignment: .trailing, spacing: 8) {
        EMMoneyText(cents: 5)
        EMMoneyText(cents: 1250)
        EMMoneyText(cents: 12_345_67, stile: .totale)
        EMMoneyText(cents: -1250)     // un reso
    }.padding()
}
#endif
