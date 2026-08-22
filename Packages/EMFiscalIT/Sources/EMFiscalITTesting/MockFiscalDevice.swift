public import EMFiscalIT
public import EMHardwareKit
import EMMoney

/// Registratore fiscale deterministico per test, preview e documentazione.
///
/// Il mock memorizza vendite e resi come ``HardwareFiscalDocument`` e genera numeri
/// documento sequenziali. Non simula normative fiscali: serve a testare routing,
/// readiness e gestione errori senza hardware fisico.
public actor MockFiscalDevice: FiscalDevice {
    private var documents: [HardwareFiscalDocument] = []
    private let documentPrefix: String
    private let configuredStatus: HardwareStatus

    /// Identificativo stabile del mock.
    public nonisolated let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public nonisolated let endpoint: HardwareEndpoint?

    /// Crea un dispositivo fiscale mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - documentPrefix: Prefisso dei numeri documento generati.
    ///   - status: Stato restituito da ``status()`` e usato per decidere se le operazioni falliscono.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-fiscal"),
        endpoint: HardwareEndpoint? = nil,
        documentPrefix: String = "MOCK",
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.documentPrefix = documentPrefix
        self.configuredStatus = status
    }

    /// Registra una vendita fiscale e restituisce un outcome sequenziale.
    public func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
        try await issueReadyDocument(.sale(receipt))
    }

    /// Registra un reso fiscale e restituisce un outcome sequenziale.
    public func refund(_ refund: FiscalRefund) async throws -> FiscalOutcome {
        try await issueReadyDocument(.refund(refund))
    }

    /// Esegue una chiusura giornaliera simulata, fallendo se il mock non e' pronto.
    public func dailyClose() async throws {
        try throwIfUnavailable()
    }

    /// Documenti fiscali ricevuti, nell'ordine di emissione.
    public func issuedDocuments() -> [HardwareFiscalDocument] {
        documents
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public nonisolated func status() async -> HardwareStatus {
        configuredStatus
    }

    private func issueReadyDocument(_ document: HardwareFiscalDocument) async throws -> FiscalOutcome {
        try throwIfUnavailable()
        documents.append(document)
        return FiscalOutcome(documentNumber: "\(documentPrefix)-\(documents.count)")
    }

    private func throwIfUnavailable() throws {
        switch configuredStatus {
        case .ready:
            return
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }
}
