import Foundation

/// Identifica stabilmente un dispositivo hardware configurato.
///
/// Usa un valore persistibile e leggibile, per esempio `"kitchen-printer"` o
/// `"main-fiscal"`. L'identificativo non deve includere dati volatili come stato
/// rete o ultimo errore: serve a collegare configurazione, diagnostica e log.
public struct HardwareDeviceID: RawRepresentable, Sendable, Hashable, Codable, CustomStringConvertible {
    /// Valore persistito e mostrabile nei log tecnici.
    public var rawValue: String

    /// Crea un identificativo dal valore grezzo.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Crea un identificativo dal valore testuale.
    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// Rappresentazione leggibile dell'identificativo.
    public var description: String { rawValue }
}

/// Endpoint fisico o logico usato da un driver hardware.
///
/// L'endpoint resta volutamente generico: alcuni driver usano solo un host LAN,
/// altri aggiungono porta o path. La costruzione dell'URL finale resta nel driver,
/// perche' e' specifica del protocollo della marca.
public struct HardwareEndpoint: Sendable, Hashable, Codable, CustomStringConvertible {
    /// Host o indirizzo IP del dispositivo.
    public var host: String
    /// Porta esplicita, quando diversa dal default del protocollo.
    public var port: Int?
    /// Path logico o endpoint del protocollo, se utile alla diagnostica.
    public var path: String?

    /// Crea un endpoint dai suoi componenti.
    public init(host: String, port: Int? = nil, path: String? = nil) {
        self.host = host
        self.port = port
        self.path = path
    }

    /// Crea un endpoint da una stringa `host` o `host:porta`.
    public init(hostAndPort: String, path: String? = nil) {
        let parts = hostAndPort.split(separator: ":", maxSplits: 1).map(String.init)
        self.host = parts.first ?? hostAndPort
        self.port = parts.dropFirst().first.flatMap(Int.init)
        self.path = path
    }

    /// Forma compatta per diagnostica e log.
    public var description: String {
        let authority = port.map { "\(host):\($0)" } ?? host
        return path.map { "\(authority)\($0)" } ?? authority
    }
}
