import Foundation

/// Importo in centesimi interi. Il denaro non passa mai per la virgola mobile.
public struct Money: Sendable, Equatable, Hashable, Comparable {
    public let cents: Int
    public init(cents: Int) { self.cents = cents }
    public static let zero = Money(cents: 0)

    /// Formato da mostrare in sala e da stampare: virgola decimale.
    public func formatted() -> String {
        rendered(decimalSeparator: ",")
    }

    /// Formato richiesto dai protocolli Epson: punto decimale.
    public var xmlValue: String {
        rendered(decimalSeparator: ".")
    }

    private func rendered(decimalSeparator: Character) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = cents.magnitude
        let fractional = String(value % 100)
        let paddedFractional = fractional.count == 1 ? "0\(fractional)" : fractional
        return "\(sign)\(value / 100)\(decimalSeparator)\(paddedFractional)"
    }

    public static func + (a: Money, b: Money) -> Money { Money(cents: a.cents + b.cents) }
    public static func - (a: Money, b: Money) -> Money { Money(cents: a.cents - b.cents) }
    public static func < (a: Money, b: Money) -> Bool { a.cents < b.cents }
}
