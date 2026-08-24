public import Foundation

/// Il livello d'attesa di una riga o di un piatto, per l'escalation cromatica del
/// passe: verde finché si è nei tempi, giallo quando si accumula, rosso in ritardo.
public enum WaitLevel: Sendable, CaseIterable {
    case calmo   // verde
    case attesa  // giallo
    case ritardo // rosso
}

/// Le soglie d'attesa in secondi. Default sensati per una cucina; restano un
/// parametro così una postazione potrà tararli senza toccare la logica.
public struct WaitThresholds: Sendable, Equatable {
    public let warning: TimeInterval
    public let late: TimeInterval

    public init(warning: TimeInterval = 8 * 60, late: TimeInterval = 15 * 60) {
        self.warning = warning
        self.late = late
    }

    public static let standard = WaitThresholds()
}

public extension WaitLevel {
    /// Il livello dati i secondi d'attesa. Sulla soglia si scatta subito al livello
    /// successivo (>=), così "15 minuti netti" è già rosso.
    static func of(ageSeconds: TimeInterval, thresholds: WaitThresholds = .standard) -> WaitLevel {
        if ageSeconds >= thresholds.late { return .ritardo }
        if ageSeconds >= thresholds.warning { return .attesa }
        return .calmo
    }
}
