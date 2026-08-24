import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

private struct DocumentoFinto: Codable, Equatable {
    @PostgresDay<RomeDay> var giornataFiscale: Date
}
private struct LottoFinto: Codable, Equatable {
    @PostgresDay<UTCDay> var scadenza: Date
}

/// La giornata fiscale è quella di Roma: `2026-08-05` comincia alle 22:00 UTC
/// del giorno prima (CEST, UTC+2).
///
/// - Note: costante verificata, non quella del piano, che valeva il 2025-08-05.
@Test func postgresDayLeggeLaGiornataFiscaleNelFusoDiRoma() throws {
    let d = try EMJSON.decoder.decode(
        DocumentoFinto.self, from: Data(#"{"giornataFiscale":"2026-08-05"}"#.utf8))
    #expect(d.giornataFiscale == Date(timeIntervalSince1970: 1_785_880_800))
}

/// Le scadenze di lotto vanno e tornano in UTC.
@Test func postgresDayLeggeLaScadenzaInUTC() throws {
    let l = try EMJSON.decoder.decode(
        LottoFinto.self, from: Data(#"{"scadenza":"2026-08-26"}"#.utf8))
    #expect(l.scadenza == Date(timeIntervalSince1970: 1_787_702_400))
}

/// Il giro completo non deve spostare il giorno.
@Test func postgresDayFaAndataERitornoSenzaSlittare() throws {
    for giorno in ["2026-01-01", "2026-08-05", "2026-12-31", "2026-03-29"] {
        let d = try EMJSON.decoder.decode(
            DocumentoFinto.self, from: Data(#"{"giornataFiscale":"\#(giorno)"}"#.utf8))
        let testo = String(decoding: try EMJSON.encoder.encode(d), as: UTF8.self)
        #expect(testo.contains("\"\(giorno)\""), "\(giorno) è slittato: \(testo)")
    }
}

@Test func postgresDayRifiutaUnGiornoIllegibile() {
    #expect(throws: (any Error).self) {
        try EMJSON.decoder.decode(
            DocumentoFinto.self, from: Data(#"{"giornataFiscale":"ieri"}"#.utf8))
    }
}

/// L'helper statico è quello che le query per giornata usano per costruire il
/// filtro: deve dare la stessa stringa da cui il giorno è stato letto.
@Test func postgresDayStringaÈLInversaDellaLettura() throws {
    let d = try EMJSON.decoder.decode(
        DocumentoFinto.self, from: Data(#"{"giornataFiscale":"2026-08-05"}"#.utf8))
    #expect(PostgresDay<RomeDay>.stringa(d.giornataFiscale) == "2026-08-05")
}
