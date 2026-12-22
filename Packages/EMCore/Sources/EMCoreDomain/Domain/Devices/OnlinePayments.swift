public import Foundation

/// Com'è un pagamento mandato a un servizio in rete.
public enum OnlinePaymentState: String, Codable, Sendable, CaseIterable {
    case inCorso = "in_corso"
    /// L'importo può essere arrivato, e non si sa altro. **Non è un rifiuto.**
    case incerto
    case approvato, negato, annullato
    /// Il servizio non ha mai ricevuto l'importo: si può riprovare.
    case nonInviato = "non_inviato"
}

/// Un pagamento mandato a SumUp, Stripe o Satispay.
public struct OnlinePayment: Sendable, Equatable {
    public let state: OnlinePaymentState
    /// Il codice da scrivere sull'incasso, quando è approvato.
    public let reference: String?
    /// Il motivo, nelle parole del servizio.
    public let detail: String?
    /// Il testo del QR da mostrare al cliente, per i servizi senza lettore.
    public let qrText: String?
    /// Quando l'importo è partito, con l'ora del server.
    public let startedAt: Date?

    public init(
        state: OnlinePaymentState, reference: String? = nil, detail: String? = nil,
        qrText: String? = nil, startedAt: Date? = nil
    ) {
        self.state = state
        self.reference = reference
        self.detail = detail
        self.qrText = qrText
        self.startedAt = startedAt
    }
}

/// Un lettore di carte registrato presso il servizio.
public struct OnlineReader: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

package protocol OnlinePaymentsBackend: Sendable {
    func start(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment
    func latest(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment?
    func cancel(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment?
    func problem(deviceID: UUID) async throws(EMCoreError) -> String?
    func readers(provider: String) async throws(EMCoreError) -> [OnlineReader]
    func pair(provider: String, code: String, name: String) async throws(EMCoreError) -> OnlineReader?
}

/// I pagamenti che passano da un servizio in rete invece che dalla rete del locale.
///
/// Non portano un importo: il server manda quello del tentativo che il conto ha
/// aperto per quel dispositivo, e senza un tentativo non parte niente.
public struct OnlinePayments: Sendable {
    private let backend: any OnlinePaymentsBackend

    package init(backend: any OnlinePaymentsBackend) {
        self.backend = backend
    }

    /// Manda l'importo del tentativo aperto. Un errore con disposizione
    /// ``MutationDisposition/mayHaveCommitted`` non autorizza a riprovare.
    public func start(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment {
        try await backend.start(deviceID: deviceID)
    }

    /// L'ultimo pagamento mandato al dispositivo, chiesto adesso al servizio.
    public func latest(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? {
        try await backend.latest(deviceID: deviceID)
    }

    /// Chiede di fermarsi. Se il cliente ha pagato nel frattempo, il risultato è
    /// un pagamento approvato.
    public func cancel(deviceID: UUID) async throws(EMCoreError) -> OnlinePayment? {
        try await backend.cancel(deviceID: deviceID)
    }

    /// Che cosa impedisce al dispositivo di incassare, o `nil` se è pronto.
    public func problem(deviceID: UUID) async throws(EMCoreError) -> String? {
        try await backend.problem(deviceID: deviceID)
    }

    /// I lettori registrati presso un servizio.
    public func readers(provider: String) async throws(EMCoreError) -> [OnlineReader] {
        try await backend.readers(provider: provider)
    }

    /// Registra un lettore col codice che mostra sullo schermo.
    public func pair(provider: String, code: String, name: String) async throws(EMCoreError) -> OnlineReader? {
        try await backend.pair(provider: provider, code: code, name: name)
    }
}
