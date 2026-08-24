public import Foundation

/// Il semaforo di scadenza di un lotto: verde finché c'è tempo, giallo quando si
/// avvicina, rosso quando è passata.
public enum ExpiryLevel: Sendable, CaseIterable {
    case ok, vicina, scaduta
}

/// Da quanti giorni prima un lotto conta come "vicino" alla scadenza.
public struct ExpiryThresholds: Sendable, Equatable {
    public let warningDays: Int

    public init(warningDays: Int = 5) { self.warningDays = warningDays }

    public static let standard = ExpiryThresholds()
}

/// I giorni interi da adesso alla scadenza; negativi se è già passata.
///
/// Conta i giorni di calendario (da mezzanotte a mezzanotte), non le 24 ore: una
/// scadenza "domani" resta 1 giorno anche alle 23:00 di oggi.
public func daysToExpiry(_ expiry: Date, now: Date) -> Int {
    let calendar = Calendar(identifier: .gregorian)
    return calendar.dateComponents([.day],
                                   from: calendar.startOfDay(for: now),
                                   to: calendar.startOfDay(for: expiry)).day ?? 0
}

public extension ExpiryLevel {
    /// Il livello di un lotto: rosso se scaduto, giallo entro la soglia, verde oltre.
    static func of(expiry: Date, now: Date,
                   thresholds: ExpiryThresholds = .standard) -> ExpiryLevel {
        let days = daysToExpiry(expiry, now: now)
        if days < 0 { return .scaduta }
        if days <= thresholds.warningDays { return .vicina }
        return .ok
    }
}
