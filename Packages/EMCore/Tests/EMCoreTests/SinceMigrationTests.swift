import Foundation
import Testing
@testable import EMCore

private struct RigaFinta: Codable, Equatable {
    let name: String
    @SinceMigration var readyCount: Int
    @SinceMigration var isCounter: Bool
}

/// Il caso che il wrapper esiste per coprire: contro un database non ancora
/// migrato la colonna manca del tutto, e la lettura deve riuscire senza quel
/// dato invece di fallire per intero.
@Test func sinceMigrationDàIlValoreNeutroQuandoLaColonnaManca() throws {
    let r = try EMJSON.decoder.decode(RigaFinta.self, from: Data(#"{"name":"12"}"#.utf8))
    #expect(r.name == "12")
    #expect(r.readyCount == 0)
    #expect(r.isCounter == false)
}

@Test func sinceMigrationLeggeIlValoreQuandoLaColonnaCÈ() throws {
    let r = try EMJSON.decoder.decode(
        RigaFinta.self,
        from: Data(#"{"name":"7","readyCount":3,"isCounter":true}"#.utf8))
    #expect(r.readyCount == 3)
    #expect(r.isCounter == true)
}

/// `null` esplicito è trattato come chiave assente, cioè dà il valore neutro.
///
/// - Note: il piano si aspettava un errore. È la parità con il comportamento
///   precedente a essere giusta: i decoder scritti a mano che questo wrapper
///   sostituisce usavano `decodeIfPresent`, che tratta `null` e assente allo
///   stesso modo. Cambiarlo qui sarebbe un cambiamento di comportamento, e il
///   refactor non ne ammette.
@Test func sinceMigrationTrattaNullComeAssente() throws {
    let r = try EMJSON.decoder.decode(
        RigaFinta.self, from: Data(#"{"name":"7","readyCount":null}"#.utf8))
    #expect(r.readyCount == 0)
}

@Test func sinceMigrationRiscriveIlValoreAvvolto() throws {
    let r = try EMJSON.decoder.decode(
        RigaFinta.self,
        from: Data(#"{"name":"7","readyCount":3,"isCounter":true}"#.utf8))
    let testo = String(decoding: try EMJSON.encoder.encode(r), as: UTF8.self)
    // Riscritte in snake_case: l'encoder porta le chiavi nella forma del
    // database, e il wrapper non si mette in mezzo.
    #expect(testo.contains("\"ready_count\":3"))
    #expect(testo.contains("\"is_counter\":true"))
}
