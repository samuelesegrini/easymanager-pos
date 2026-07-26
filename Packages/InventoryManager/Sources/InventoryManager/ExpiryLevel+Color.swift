import SwiftUI

public extension ExpiryLevel {
    /// Il colore del semaforo scadenze: verde in tempo, giallo vicino, rosso scaduto.
    var color: Color {
        switch self {
        case .ok: .green
        case .vicina: .yellow
        case .scaduta: .red
        }
    }

    /// L'etichetta leggibile del livello, per accessibilità e liste.
    var label: LocalizedStringKey {
        switch self {
        case .ok: "In tempo"
        case .vicina: "In scadenza"
        case .scaduta: "Scaduto"
        }
    }
}
