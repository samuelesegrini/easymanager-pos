import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// I formati di data che PostgREST manda davvero, catturati dal Supabase
/// locale il 2026-08-06. `EMJSON` deve accettarli tutti: è il contratto che
/// oggi regge la produzione.
@Test func emJSONDecodeOgniFormatoDiDataDiPostgREST() throws {
    struct Riga: Decodable { let createdAt: Date }
    let campioni = [
        "2026-08-06T07:42:17.973964+00:00",  // microsecondi + offset: la forma vera
        "2026-08-06T07:42:17.973+00:00",     // millisecondi
        "2026-08-06T07:42:17+00:00",         // senza frazioni
        "2026-08-06T07:42:17.973964Z",       // designatore Z
        "2026-07-19T10:00:00Z",
        "2026-08-06T07:42:17",               // senza fuso: supabase lo accetta
    ]
    for campione in campioni {
        let json = Data(#"{"createdAt":"\#(campione)"}"#.utf8)
        let riga = try EMJSON.decoder.decode(Riga.self, from: json)
        #expect(riga.createdAt.timeIntervalSince1970 > 1_700_000_000,
                "\(campione) non decodificato")
    }
}

/// Una data non ISO8601 deve sollevare, non passare silenziosamente.
@Test func emJSONRifiutaUnaDataNonValida() {
    struct Riga: Decodable { let createdAt: Date }
    let json = Data(#"{"createdAt":"non è una data"}"#.utf8)
    #expect(throws: (any Error).self) {
        try EMJSON.decoder.decode(Riga.self, from: json)
    }
}

/// L'encoder scrive le date nella forma che PostgREST accetta.
///
/// - Note: la costante è `2026-08-06T07:42:17Z` verificata, non l'epoch scritto
///   nel piano: quello valeva il 2025-08-06, un anno esatto prima. Stesso
///   scarto nelle altre due costanti del piano (giornata fiscale e scadenza di
///   lotto), corrette allo stesso modo dove compaiono.
@Test func emJSONCodificaLeDateInISO8601() throws {
    struct Riga: Encodable { let quando: Date }
    let data = try EMJSON.encoder.encode(Riga(quando: Date(timeIntervalSince1970: 1_786_002_137)))
    let testo = String(decoding: data, as: UTF8.self)
    #expect(testo.contains("2026-08-06T"), "atteso ISO8601, ottenuto \(testo)")
}
