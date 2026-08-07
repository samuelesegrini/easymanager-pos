import SwiftUI

/// Uno stato da mostrare, nel vocabolario unico dell'app.
///
/// Il **ruolo** porta colore e forma e viene da un insieme chiuso; il **simbolo**
/// e l'**etichetta** appartengono al singolo stato e li sceglie il dominio. Così
/// due stati conclusi condividono il grigio senza confondersi, e nessun dominio
/// può inventarsi una tinta.
///
/// Le conversioni dai tipi di dominio (`EMStatus(table:)`, `EMStatus(line:)`)
/// vivono nei pacchetti di dominio: `EMDesignSystem` non conosce `EMCore`.
///
/// ```swift
/// EMStatus(role: .richiamo, symbol: "bell.badge.fill",
///          label: "Da servire", priority: 3)
/// ```
public struct EMStatus: Sendable, Equatable, Identifiable {
    /// Il significato, da cui derivano colore e forma.
    public let role: EMStatusRole
    /// L'SF Symbol dello stato specifico.
    public let symbol: String
    /// L'etichetta **già localizzata**, che è anche ciò che VoiceOver pronuncia.
    ///
    /// È una `String` e non una `LocalizedStringResource` di proposito: una
    /// risorsa costruita dentro un pacchetto cerca le traduzioni nel bundle
    /// principale, non nel proprio, e si porterebbe dietro il testo italiano
    /// sbagliato senza dire niente. Chi costruisce lo stato risolve la stringa
    /// nel proprio bundle — `String(localized: "…", bundle: .module)` — che è
    /// come il resto del progetto già lavora.
    public let label: String
    /// Quale stato vince quando su uno stesso oggetto ne valgono due.
    /// Numeri più alti vincono; la scala è di dominio, non globale.
    public let priority: Int

    public init(role: EMStatusRole, symbol: String,
                label: String, priority: Int = 0) {
        self.role = role
        self.symbol = symbol
        self.label = label
        self.priority = priority
    }

    public var id: String { "\(role.rawValue)-\(symbol)" }

    /// Lo stato che prevale in un insieme, o `nil` se l'insieme è vuoto.
    ///
    /// A parità di priorità vince il primo dell'elenco: l'ordine è quello che il
    /// dominio dichiara, quindi l'esito è ripetibile invece che casuale.
    public static func piuUrgente(_ statuses: [EMStatus]) -> EMStatus? {
        statuses.max { $0.priority < $1.priority }
            .flatMap { vincitore in
                statuses.first { $0.priority == vincitore.priority }
            }
    }
}
