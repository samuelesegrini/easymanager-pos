import Foundation

/// Un tipo che ha un valore neutro: `0` per `Int`, `false` per `Bool`.
///
/// È il default che ``SinceMigration`` usa quando la colonna manca, ed è lo
/// stesso default che la colonna ha sul database.
public protocol ValoreNeutro {
    /// Il valore neutro del tipo.
    init()
}

extension Int: ValoreNeutro {}
extension Bool: ValoreNeutro {}

/// Una colonna arrivata con una migrazione successiva a quella che ha creato
/// la tabella.
///
/// Contro un database non ancora migrato la chiave manca dal payload, e il
/// decoder sintetizzato farebbe fallire la lettura **intera** — la mappa di
/// sala, il conto aperto — invece di mostrarla senza quel dato. Qui manca
/// significa valore neutro, che è anche il default della colonna sul database.
///
/// ```swift
/// @SinceMigration public private(set) var readyCount: Int   // migrazione 00013
/// @SinceMigration public private(set) var isCounter: Bool   // migrazione 00019
/// ```
///
/// Un `null` esplicito conta come chiave assente: è il comportamento dei
/// decoder scritti a mano che questo wrapper sostituisce, che usavano
/// `decodeIfPresent`.
///
/// Solo per le proprietà **non** opzionali: per un `Optional` il decoder
/// sintetizzato usa già `decodeIfPresent`, e una chiave assente dà `nil` da sé.
@propertyWrapper
public struct SinceMigration<Value>: Codable, Sendable, Equatable, Hashable
where Value: Codable & Sendable & Hashable & ValoreNeutro {
    public var wrappedValue: Value

    /// Avvolge un valore, o parte da quello neutro.
    public init(wrappedValue: Value = Value()) { self.wrappedValue = wrappedValue }

    public init(from decoder: any Decoder) throws {
        wrappedValue = try Value(from: decoder)
    }

    public func encode(to encoder: any Encoder) throws {
        try wrappedValue.encode(to: encoder)
    }
}

extension KeyedDecodingContainer {
    /// Il gancio che rende ``SinceMigration`` un default invece di un errore.
    ///
    /// Il decoder sintetizzato chiama **questa** per le proprietà avvolte,
    /// perché è più specifica della `decode(_:forKey:)` generica.
    func decode<Value>(
        _ type: SinceMigration<Value>.Type, forKey key: Key
    ) throws -> SinceMigration<Value> {
        try decodeIfPresent(SinceMigration<Value>.self, forKey: key) ?? SinceMigration()
    }
}
