import Foundation

/// I parametri di una chiamata RPC a PostgREST.
///
/// I `nil` viaggiano come `null` espliciti. PostgREST risolve l'overload di una
/// funzione per nome e arità, quindi una chiave omessa può fargli cercare una
/// funzione diversa.
public struct RPCParams: Encodable {
    private let values: [String: (any Encodable)?]

    /// Crea i parametri di una RPC.
    /// - Parameter values: I parametri per nome. Un valore `nil` viene scritto
    ///   come `null`, non omesso.
    public init(_ values: [String: (any Encodable)?]) {
        self.values = values
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: ParameterName.self)
        for (name, value) in values {
            guard let value else {
                try container.encodeNil(forKey: ParameterName(name))
                continue
            }
            try container.encode(value, forKey: ParameterName(name))
        }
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
