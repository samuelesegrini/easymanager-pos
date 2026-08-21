import Foundation

/// Stampante deterministica per test, preview e documentazione.
///
/// Il mock conserva in memoria i documenti ricevuti ed espone uno stato configurabile.
/// Essendo un actor, puo' essere condiviso fra task nei test senza data race.
public actor MockPrintDevice: PrintDevice {
    private var documents: [PrintDocument] = []
    private let configuredStatus: HardwareStatus

    /// Identificativo stabile del mock.
    public nonisolated let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public nonisolated let endpoint: HardwareEndpoint?

    /// Crea una stampante mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - status: Stato restituito da ``status()`` e usato per decidere se `print(_:)` fallisce.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-print"),
        endpoint: HardwareEndpoint? = nil,
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.configuredStatus = status
    }

    /// Registra il documento in memoria o lancia l'issue configurato.
    public func print(_ document: PrintDocument) async throws {
        switch configuredStatus {
        case .ready:
            documents.append(document)
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }

    /// Documenti ricevuti, nell'ordine di stampa.
    public func printedDocuments() -> [PrintDocument] {
        documents
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public nonisolated func status() async -> HardwareStatus {
        configuredStatus
    }
}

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

/// POS deterministico per test, preview e documentazione.
///
/// Restituisce sempre l'outcome configurato quando lo stato e' pronto; altrimenti
/// lancia l'issue associato allo stato degradato o indisponibile.
public struct MockPaymentDevice: PaymentDevice {
    /// Identificativo stabile del mock.
    public let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public let endpoint: HardwareEndpoint?
    private let outcome: PaymentOutcome
    private let configuredStatus: HardwareStatus

    /// Crea un terminale di pagamento mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - outcome: Risultato restituito da ``pay(_:)`` quando il mock e' pronto.
    ///   - status: Stato restituito da ``status()`` e usato per decidere se `pay(_:)` fallisce.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-payment"),
        endpoint: HardwareEndpoint? = nil,
        outcome: PaymentOutcome = .approved(reference: "POS-MOCK"),
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.outcome = outcome
        self.configuredStatus = status
    }

    /// Restituisce l'outcome configurato o lancia l'issue corrente.
    public func pay(_ amount: Money) async throws -> PaymentOutcome {
        switch configuredStatus {
        case .ready:
            outcome
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public func status() async -> HardwareStatus {
        configuredStatus
    }
}

/// Scanner deterministico per test, preview e documentazione.
///
/// Espone i valori configurati come ``AsyncStream`` finito, preservando la stessa forma
/// asincrona di uno scanner reale senza dipendere da fotocamera o periferiche USB.
public struct MockScanDevice: ScanDevice {
    /// Identificativo stabile del mock.
    public let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public let endpoint: HardwareEndpoint?
    private let values: [String]

    /// Crea uno scanner mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - values: Codici emessi dal flusso, nell'ordine dato.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-scan"),
        endpoint: HardwareEndpoint? = nil,
        values: [String] = []
    ) {
        self.id = id
        self.endpoint = endpoint
        self.values = values
    }

    /// Flusso finito dei codici configurati.
    public var codes: AsyncStream<String> {
        AsyncStream { continuation in
            for value in values {
                continuation.yield(value)
            }
            continuation.finish()
        }
    }
}
