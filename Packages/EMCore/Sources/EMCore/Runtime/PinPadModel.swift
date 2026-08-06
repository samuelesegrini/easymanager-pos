import Observation

/// Lo stato osservabile di un tastierino PIN a lunghezza fissa.
///
/// Accumula le cifre digitate fino a ``length`` e le espone come ``code`` quando
/// sono complete. È l'`@Observable` dietro `EMDesignSystem.PinPadView`; la
/// verifica vera e propria spetta a ``PinService``.
@Observable
@MainActor
public final class PinPadModel {
    /// Le cifre digitate finora, in ordine.
    public private(set) var digits: [Int] = []
    /// La lunghezza del PIN: quante cifre servono per completarlo.
    public let length = 4

    /// Crea un tastierino vuoto.
    public init() {}

    /// Il codice completo come stringa, oppure `nil` finché mancano cifre.
    public var code: String? {
        digits.count == length ? digits.map(String.init).joined() : nil
    }

    /// Aggiunge una cifra, se valida (0–9) e se il PIN non è già completo.
    /// - Parameter digit: La cifra premuta.
    public func tap(_ digit: Int) {
        guard (0...9).contains(digit), digits.count < length else { return }
        digits.append(digit)
    }

    /// Cancella l'ultima cifra digitata, se presente.
    public func deleteLast() { _ = digits.popLast() }
    /// Azzera tutte le cifre digitate.
    public func clear() { digits.removeAll() }
}
