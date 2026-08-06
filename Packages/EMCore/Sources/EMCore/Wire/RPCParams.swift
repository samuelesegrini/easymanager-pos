import Foundation

/// I parametri di una chiamata RPC a PostgREST.
///
/// I `nil` viaggiano come `null` **espliciti**, ed è l'unica ragione per cui
/// questo tipo esiste: PostgREST risolve l'overload di una funzione per nome e
/// arità, quindi una chiave che sparisce dal JSON — come farebbe l'`encode`
/// sintetizzato per un opzionale nullo — gli fa cercare un'altra funzione, che
/// di solito non esiste.
///
/// Prima di questo tipo la stessa regola era riscritta a mano in 17 `struct
/// Params` locali, ognuna con il proprio `encode(to:)` e le proprie
/// `CodingKeys`.
///
/// Le chiavi si scrivono come le vuole il database (`p_order_id`): sono già in
/// snake_case, e `convertToSnakeCase` le lascia invariate.
///
/// ```swift
/// try await client.rpc("record_payment", params: RPCParams([
///     "p_order_id": orderId,
///     "p_staff_id": staffId,        // nil -> "p_staff_id": null
/// ])).execute().value
/// ```
public struct RPCParams: Encodable {
    private let values: [String: (any Encodable)?]

    /// Crea i parametri di una RPC.
    /// - Parameter values: I parametri per nome. Un valore `nil` viene scritto
    ///   come `null`, non omesso.
    public init(_ values: [String: (any Encodable)?]) {
        self.values = values
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: NomeParametro.self)
        for (nome, valore) in values {
            guard let valore else {
                try container.encodeNil(forKey: NomeParametro(nome))
                continue
            }
            try container.encode(valore, forKey: NomeParametro(nome))
        }
    }

    /// Una chiave costruita a runtime dal nome del parametro.
    private struct NomeParametro: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ stringValue: String) { self.stringValue = stringValue }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
}
