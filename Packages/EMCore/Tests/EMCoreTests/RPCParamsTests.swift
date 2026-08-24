import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// La ragione per cui `RPCParams` esiste: PostgREST risolve l'overload di una
/// funzione per arità, quindi un parametro nullo deve arrivare come `null`
/// esplicito. Se sparisse dal JSON, il server cercherebbe un'altra funzione.
@Test func rpcParamsScriveINilComeNullEspliciti() throws {
    let params = RPCParams([
        "p_order_id": "3fef3958-8d71-4712-ba2b-432c399a4966",
        "p_staff_id": nil,
        "p_amount_cents": 1250,
    ])
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let testo = String(decoding: try encoder.encode(params), as: UTF8.self)
    #expect(testo.contains("\"p_staff_id\":null"))
    #expect(testo.contains("\"p_amount_cents\":1250"))
    #expect(testo.contains("\"p_order_id\":\"3fef3958-8d71-4712-ba2b-432c399a4966\""))
}

/// Le chiavi sono già in snake_case: `convertToSnakeCase` deve lasciarle stare.
@Test func rpcParamsNonVieneRiscrittoDallaStrategiaSulleChiavi() throws {
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    let testo = String(decoding: try encoder.encode(RPCParams(["p_table_id": 1])), as: UTF8.self)
    #expect(testo.contains("\"p_table_id\""))
}

@Test func rpcParamsCodificaITipiCheLeRPCUsano() throws {
    let params = RPCParams([
        "p_uuid": UUID(uuidString: "3fef3958-8d71-4712-ba2b-432c399a4966"),
        "p_stringa": "contanti",
        "p_intero": 42,
        "p_doppio": 1.5,
        "p_booleano": true,
        "p_righe": [NewOrderLine(menuItemId: UUID(), quantity: 2)],
    ])
    let testo = String(decoding: try EMJSON.encoder.encode(params), as: UTF8.self)
    #expect(testo.contains("\"p_stringa\":\"contanti\""))
    #expect(testo.contains("\"p_intero\":42"))
    #expect(testo.contains("\"p_booleano\":true"))
    #expect(testo.contains("\"menu_item_id\"") || testo.contains("\"menuItemId\""))
}

@Test func postgresRPCParamsAggiungeIlPrefissoDeiParametriSoloQuandoServe() throws {
    // `UUID` si codifica con `uuidString`, che e' MAIUSCOLO: l'atteso si ricava
    // dall'UUID stesso invece di ripetere il literal, cosi' il test non si rompe
    // sul solo maiuscolo/minuscolo. A Postgres la differenza non importa.
    let orderId = try #require(UUID(uuidString: "3fef3958-8d71-4712-ba2b-432c399a4966"))
    let params = RPCParams.postgres([
        "order_id": orderId,
        "p_staff_id": nil,
        "amount_cents": 1250,
    ])

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let testo = String(decoding: try encoder.encode(params), as: UTF8.self)

    #expect(testo.contains("\"p_order_id\":\"\(orderId.uuidString)\""))
    #expect(testo.contains("\"p_staff_id\":null"))
    #expect(testo.contains("\"p_amount_cents\":1250"))
    #expect(!testo.contains("\"order_id\""))
}
