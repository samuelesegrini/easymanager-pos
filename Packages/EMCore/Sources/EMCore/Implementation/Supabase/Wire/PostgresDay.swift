internal import Foundation

/// Il fuso con cui si legge e si scrive una colonna `date` di Postgres.
///
/// Non è un dettaglio: `date` è un giorno senza orario, e trasformarlo in un
/// `Date` significa scegliere a che ora comincia. La scelta cambia da colonna a
/// colonna, e va detta dove la colonna è dichiarata.
protocol PostgresDayZone: Sendable {
    /// Il fuso in cui il giorno comincia.
    static var timeZone: TimeZone { get }
}

/// Il fuso del locale: la giornata **fiscale** è quella di Roma, non di UTC.
enum RomeDay: PostgresDayZone {
    static let timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
}

/// UTC: per le date che si scrivono e si rileggono senza riferimento al locale,
/// come le scadenze di lotto. Scriverle e leggerle nello stesso fuso è ciò che
/// impedisce a una scadenza di slittare di un giorno.
enum UTCDay: PostgresDayZone {
    static let timeZone = TimeZone.gmt
}

/// Una colonna `date` di Postgres: un giorno senza orario, come `"2026-08-05"`.
///
/// Il decoder configurato per i timestamp ISO8601 completi la rifiuterebbe, e
/// prima di questo wrapper il caso era risolto a mano in tre punti, con tre
/// `DateFormatter` quasi identici.
///
/// Il parametro di fuso rende visibile nella dichiarazione una distinzione che
/// prima viveva in un commento:
///
/// ```swift
/// @PostgresDay<RomeDay> public private(set) var docDate: Date  // giornata fiscale
/// @PostgresDay<UTCDay>  public private(set) var expiry: Date   // scadenza di lotto
/// ```
@propertyWrapper
struct PostgresDay<Zone: PostgresDayZone>: Codable, Sendable, Equatable, Hashable {
    var wrappedValue: Date

    /// Avvolge un giorno già in forma di `Date`.
    init(wrappedValue: Date) { self.wrappedValue = wrappedValue }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let grezzo = try container.decode(String.self)
        guard let giorno = Self.formatter.date(from: grezzo) else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "giornata non leggibile: \(grezzo)")
        }
        wrappedValue = giorno
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Self.formatter.string(from: wrappedValue))
    }

    /// Un giorno nella forma che il database si aspetta (`"2026-08-05"`).
    ///
    /// Serve a chi costruisce un filtro per giornata: la query si scrive con la
    /// stessa regola con cui la colonna si legge.
    static func stringa(_ date: Date) -> String {
        formatter.string(from: date)
    }

    static func date(_ value: String) throws -> Date {
        guard let date = formatter.date(from: value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "giornata non leggibile: \(value)")
            )
        }
        return date
    }

    /// `en_US_POSIX` e calendario gregoriano espliciti: con la lingua di
    /// sistema, un calendario non gregoriano scriverebbe un anno diverso e la
    /// query per giornata non troverebbe più niente.
    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = Zone.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
