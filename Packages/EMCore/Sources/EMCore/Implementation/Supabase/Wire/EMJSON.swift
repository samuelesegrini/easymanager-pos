internal import EMCoreDomain
internal import Foundation

/// L'unico encoder e l'unico decoder del pacchetto: quelli che il
/// `SupabaseClient` usa per parlare col database, **e** quelli con cui i test
/// verificano di saperlo fare.
///
/// Prima esistevano separati: `emJSONDecoder` viveva solo nei test e accettava
/// formati di data diversi da quelli del decoder vero, quindi i test
/// validavano una decodifica che in produzione non avveniva mai.
///
/// La strategia delle date è quella di supabase-swift
/// (`Sources/Helpers/DateFormatter.swift`), replicata qui perché è `package` e
/// non la si può importare: si tenta prima con le frazioni di secondo, poi
/// senza. PostgREST manda microsecondi e offset
/// (`2026-08-06T07:42:17.973964+00:00`), ed entrambe le varianti li leggono.
enum EMJSON {
    /// Il decoder delle risposte del database.
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        // La regola «snake_case sul database, camelCase in Swift» sta qui, una
        // volta sola. Prima era riscritta a mano in 37 enum CodingKeys.
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let stringa = try container.decode(String.self)
            guard let data = parseTimestamp(stringa) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "data non ISO8601: \(stringa)")
            }
            return data
        }
        return decoder
    }()

    /// L'encoder dei corpi delle richieste.
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .custom { data, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(data.formatted(timestampStyle(frazioni: true)))
        }
        return encoder
    }()

    /// Il formato ISO8601 di PostgREST. Senza `.timeZone()`: l'offset nella
    /// stringa viene letto lo stesso, ed è così che lo fa supabase-swift.
    private static func timestampStyle(frazioni: Bool) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle()
            .year().month().day()
            .dateTimeSeparator(.standard)
            .time(includingFractionalSeconds: frazioni)
    }

    /// Legge un timestamp di PostgREST, con o senza frazioni di secondo.
    static func parseTimestamp(_ stringa: String) -> Date? {
        if let data = try? Date(stringa, strategy: timestampStyle(frazioni: true)) {
            return data
        }
        return try? Date(stringa, strategy: timestampStyle(frazioni: false))
    }
}
