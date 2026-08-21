public import Foundation

/// Stato sintetico di un dispositivo, compatibile con le superfici admin esistenti.
///
/// Usa ``HardwareStatus`` quando serve distinguere fra degradato e indisponibile.
/// `DeviceHealth` resta un adapter leggero per viste o API che espongono solo ok/failure.
public enum DeviceHealth: Sendable, Equatable {
    /// Il dispositivo ha risposto al controllo di salute.
    case ok
    /// Il dispositivo ha fallito il controllo con un messaggio gia' mostrabile.
    case failing(String)
}

/// Riga diagnostica prodotta da ``HardwareHub`` per un singolo dispositivo registrato.
public struct HardwareDiagnosticEntry: Sendable, Equatable {
    /// Identificativo stabile dichiarato dal driver.
    public var id: HardwareDeviceID
    /// Ruolo operativo usato per ordinamento, routing e UI admin.
    public var role: HardwareRole
    /// Chiave di routing opzionale, per esempio il reparto di una stampante.
    public var key: String?
    /// Endpoint fisico o logico, quando il driver puo' esporlo senza segreti.
    public var endpoint: HardwareEndpoint?
    /// Capability dichiarate dal dispositivo.
    public var capabilities: Set<HardwareCapability>
    /// Stato osservato durante lo snapshot.
    public var status: HardwareStatus

    /// Crea una riga diagnostica immutabile rispetto al momento del controllo.
    ///
    /// - Parameters:
    ///   - id: Identificativo stabile del dispositivo.
    ///   - role: Ruolo operativo principale.
    ///   - key: Chiave di routing opzionale.
    ///   - endpoint: Endpoint da mostrare in diagnostica.
    ///   - capabilities: Funzioni supportate dal dispositivo.
    ///   - status: Stato normalizzato osservato.
    public init(
        id: HardwareDeviceID,
        role: HardwareRole,
        key: String? = nil,
        endpoint: HardwareEndpoint? = nil,
        capabilities: Set<HardwareCapability>,
        status: HardwareStatus
    ) {
        self.id = id
        self.role = role
        self.key = key
        self.endpoint = endpoint
        self.capabilities = capabilities
        self.status = status
    }
}

/// Snapshot diagnostico coerente dell'hardware configurato.
///
/// Lo snapshot raccoglie lo stato dei dispositivi registrati in un singolo passaggio
/// asincrono. Le entries sono valori `Sendable`, quindi possono essere passate alla UI,
/// serializzate in log tecnici o confrontate nei test senza trattenere i driver.
public struct HardwareDiagnosticSnapshot: Sendable, Equatable {
    /// Data di generazione dello snapshot.
    public var generatedAt: Date
    /// Righe diagnostiche ordinate in modo stabile da ``HardwareHub``.
    public var entries: [HardwareDiagnosticEntry]

    /// Crea uno snapshot diagnostico.
    ///
    /// - Parameters:
    ///   - generatedAt: Data da associare al controllo; default: `Date()`.
    ///   - entries: Righe diagnostiche gia' calcolate.
    public init(generatedAt: Date = Date(), entries: [HardwareDiagnosticEntry]) {
        self.generatedAt = generatedAt
        self.entries = entries
    }

    /// `true` se almeno un dispositivo non e' in stato ``HardwareStatus/ready``.
    public var hasFailures: Bool {
        entries.contains { entry in
            if case .ready = entry.status { return false }
            return true
        }
    }
}
