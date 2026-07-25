import SwiftUI

public extension WaitLevel {
    /// Il colore dell'escalation: verde in tempo, giallo in accumulo, rosso in ritardo.
    var color: Color {
        switch self {
        case .calmo: .green
        case .attesa: .yellow
        case .ritardo: .red
        }
    }
}
