public import EMHardwareKit
public import EMMoney
import Foundation

// I doppi deterministici del kit hardware.
//
// Stavano nel target principale, dietro un *trait* SwiftPM chiamato
// `MockHardware` — che non gatava niente: nei sorgenti non c'era un solo `#if`,
// e nessun consumatore abilitava il trait. Il risultato è che questi mock
// venivano compilati dentro ogni build di release spedita a un locale.
//
// Un trait è un meccanismo di *configurazione di build* usato per un problema di
// *confine di prodotto*, ed era già fallito in silenzio una volta. Un prodotto
// separato si vede nel `Package.swift`, si vede nel grafo delle dipendenze, e
// non si linka per sbaglio.

/// Stampante deterministica per test, preview e documentazione.
///
/// Il mock conserva in memoria i documenti ricevuti ed espone uno stato configurabile.
/// Essendo un actor, puo' essere condiviso fra task nei test senza data race.
public actor MockPrintDevice: PrintDevice, CashDrawerDevice {
    private var documents: [PrintDocument] = []
    private var drawerOpenings = 0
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

    /// Conta un'apertura del cassetto o lancia l'issue configurato.
    public func openDrawer() async throws {
        switch configuredStatus {
        case .ready: drawerOpenings += 1
        case .degraded(let issue), .unavailable(let issue): throw issue
        }
    }

    /// Stampa, e apre il cassetto.
    public nonisolated var capabilities: Set<HardwareCapability> { [.printDocument, .cashDrawer] }

    /// Quante volte il cassetto è stato aperto.
    public func openedDrawerCount() -> Int { drawerOpenings }

    /// Documenti ricevuti, nell'ordine di stampa.
    public func printedDocuments() -> [PrintDocument] {
        documents
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public nonisolated func status() async -> HardwareStatus {
        configuredStatus
    }
}

/// POS deterministico per test, preview e documentazione.
///
/// Restituisce sempre l'outcome configurato quando lo stato e' pronto; altrimenti
/// lancia l'issue associato allo stato degradato o indisponibile.
public struct MockPaymentDevice: PaymentInquiryDevice {
    /// Identificativo stabile del mock.
    public let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public let endpoint: HardwareEndpoint?
    private let outcome: PaymentOutcome
    private let last: PaymentRecord?
    private let configuredStatus: HardwareStatus

    /// Crea un terminale di pagamento mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - outcome: Risultato restituito da ``pay(_:)`` quando il mock e' pronto.
    ///   - lastPayment: L'operazione che il terminale ricorda.
    ///   - status: Stato restituito da ``status()`` e usato per decidere se `pay(_:)` fallisce.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-payment"),
        endpoint: HardwareEndpoint? = nil,
        outcome: PaymentOutcome = .approved(reference: "POS-MOCK"),
        lastPayment: PaymentRecord? = nil,
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.outcome = outcome
        self.last = lastPayment
        self.configuredStatus = status
    }

    /// Paga, e sa dire com'è finita l'ultima volta.
    public var capabilities: Set<HardwareCapability> { [.electronicPayment, .paymentInquiry] }

    /// L'operazione configurata, o l'issue corrente.
    public func lastPayment() async throws -> PaymentRecord? {
        switch configuredStatus {
        case .ready:
            last
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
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
/// Espone i valori configurati come `AsyncStream` finito, preservando la stessa forma
/// asincrona di uno scanner reale senza dipendere da fotocamera o periferiche USB.
public struct MockScanDevice: ScanDevice {
    /// Identificativo stabile del mock.
    public let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public let endpoint: HardwareEndpoint?
    private let values: [String]
    private let configuredStatus: HardwareStatus

    /// Crea uno scanner mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - values: Codici emessi dal flusso, nell'ordine dato.
    ///   - status: Stato restituito da ``status()``.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-scan"),
        endpoint: HardwareEndpoint? = nil,
        values: [String] = [],
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.values = values
        self.configuredStatus = status
    }

    /// Apre una sessione che emette i codici configurati e finisce.
    public func scan() -> AsyncStream<String> {
        AsyncStream { continuation in
            for value in values {
                continuation.yield(value)
            }
            continuation.finish()
        }
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public func status() async -> HardwareStatus {
        configuredStatus
    }
}

/// Display cliente deterministico per test, preview e documentazione.
///
/// Conserva in memoria le righe mostrate, così un test può verificare *cosa* ha
/// visto il cliente senza avere un display sul banco.
public actor MockCustomerDisplayDevice: CustomerDisplayDevice {
    /// Una riga mostrata al cliente.
    public struct Shown: Sendable, Equatable {
        /// Testo mostrato.
        public var text: String
        /// Totale affiancato, se presente.
        public var total: Money?
    }

    private var shown: [Shown] = []
    private let configuredStatus: HardwareStatus

    /// Identificativo stabile del mock.
    public nonisolated let id: HardwareDeviceID
    /// Endpoint opzionale usato per simulare configurazioni reali.
    public nonisolated let endpoint: HardwareEndpoint?

    /// Crea un display cliente mock.
    ///
    /// - Parameters:
    ///   - id: Identificativo da esporre in diagnostica.
    ///   - endpoint: Endpoint opzionale da mostrare negli snapshot.
    ///   - status: Stato restituito da ``status()`` e usato per decidere se le
    ///     operazioni falliscono.
    public init(
        id: HardwareDeviceID = HardwareDeviceID("mock-customer-display"),
        endpoint: HardwareEndpoint? = nil,
        status: HardwareStatus = .ready
    ) {
        self.id = id
        self.endpoint = endpoint
        self.configuredStatus = status
    }

    /// Registra la riga mostrata o lancia l'issue configurato.
    public func display(_ text: String, total: Money?) async throws {
        switch configuredStatus {
        case .ready:
            shown.append(Shown(text: text, total: total))
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }

    /// Svuota il display.
    public func clear() async throws {
        switch configuredStatus {
        case .ready:
            shown.removeAll()
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }

    /// Le righe mostrate, nell'ordine.
    public func shownLines() -> [Shown] {
        shown
    }

    /// Stato deterministico configurato nell'inizializzatore.
    public nonisolated func status() async -> HardwareStatus {
        configuredStatus
    }
}
