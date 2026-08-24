internal import EMCoreDomain
internal import Foundation

/// I parametri di una chiamata RPC a PostgREST.
///
/// I `nil` viaggiano come `null` espliciti. PostgREST risolve l'overload di una
/// funzione per nome e arità, quindi una chiave omessa può fargli cercare una
/// funzione diversa.
struct RPCParams: Encodable {
    private let values: [String: (any Encodable)?]

    /// Crea i parametri di una RPC.
    /// - Parameter values: I parametri per nome. Un valore `nil` viene scritto
    ///   come `null`, non omesso.
    init(_ values: [String: (any Encodable)?]) {
        self.values = values
    }

    /// Crea i parametri per una funzione PostgreSQL esposta via PostgREST RPC.
    ///
    /// Le RPC del progetto usano il prefisso `p_` sui nomi dei parametri. Chi
    /// chiama passa il nome di dominio (`"order_id"`, `"staff_id"`); questo
    /// metodo applica il prefisso una volta sola. Per payload di tabelle
    /// (`insert`, `update`, `upsert`) usa invece ``init(_:)``.
    static func postgres(_ values: [String: (any Encodable)?]) -> RPCParams {
        RPCParams(Dictionary(uniqueKeysWithValues: values.map { name, value in
            (postgresName(for: name), value)
        }))
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: ParameterName.self)
        for (name, value) in values {
            guard let value else {
                try container.encodeNil(forKey: ParameterName(name))
                continue
            }
            try container.encode(value, forKey: ParameterName(name))
        }
    }

    private static func postgresName(for name: String) -> String {
        name.hasPrefix("p_") ? name : "p_\(name)"
    }

    private struct ParameterName: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(_ stringValue: String) {
            self.stringValue = stringValue
        }

        init?(stringValue: String) {
            self.stringValue = stringValue
        }

        init?(intValue: Int) {
            nil
        }
    }
}
