public import EMDesignSystem
public import Foundation
public import EMCoreDomain

public enum LoyaltyDataFailure: FallimentoLeggibile, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String?)
    case unauthenticated
    case notFound(String)
    case rejected(String)
    case invalidResponse(String)
    case backend(String?)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    /// L'esito, nel vocabolario condiviso: le parole stanno in EMDesignSystem,
    /// il tipo resta di questo pacchetto.
    public var esito: EsitoDiPersistenza {
        switch self {
        case .cancelled: .annullata
        case .mutationMayHaveCommitted: .esitoIncerto
        case .unavailable: .serverNonRaggiungibile
        case .unauthenticated: .sessioneScaduta
        case .notFound(let cosa): .nonTrovato(cosa)
        case .rejected(let codice): .rifiutata(codice)
        case .invalidResponse: .rispostaNonValida
        case .backend: .nonRiuscita
        }
    }

    public var displayMessage: String { esito.displayMessage }

    /// Ogni caso di ``EMCoreError`` ha una risposta esplicita: un `default` che
    /// stringifica l'errore rimetterebbe il vocabolario di EMCore dentro questo
    /// pacchetto, che è esattamente ciò che la seam esiste per impedire.
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .connectivity(let failure):
            self = .unavailable(failure.diagnosticCode)
        case .configuration:
            self = .unavailable("configuration")
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .rejected("forbidden")
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .notFound(reference.kind)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        case .backend(let failure):
            self = .backend(failure.diagnosticCode)
        }
    }
}

public protocol LoyaltyData: Sendable {
    func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview
    func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings
    func saveSettings(
        centsPerPoint: Int, pointValueCents: Int
    ) async throws(LoyaltyDataFailure)
    func suspendedOrders(customerID: UUID) async throws(LoyaltyDataFailure) -> [Order]
    func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints?
    func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints?
    func createCustomer(
        name: String, contact: String?, cardCode: String?
    ) async throws(LoyaltyDataFailure) -> UUID
    func redeem(customerID: UUID, points: Int) async throws(LoyaltyDataFailure) -> Int
}

public struct EMCoreLoyaltyData: LoyaltyData {
    private let loyalty: Loyalty

    public init(loyalty: Loyalty) { self.loyalty = loyalty }

    public func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview {
        try await translate { try await loyalty.overview() }
    }

    public func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings {
        try await translate { try await loyalty.settings() }
    }

    public func saveSettings(
        centsPerPoint: Int,
        pointValueCents: Int
    ) async throws(LoyaltyDataFailure) {
        try await translate {
            try await loyalty.saveSettings(
                centsPerPoint: centsPerPoint,
                pointValueCents: pointValueCents
            )
        }
    }

    public func suspendedOrders(
        customerID: UUID
    ) async throws(LoyaltyDataFailure) -> [Order] {
        try await translate { try await loyalty.suspendedOrders(customerId: customerID) }
    }

    public func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints? {
        try await translate { try await loyalty.byCard(code) }
    }

    public func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints? {
        try await translate { try await loyalty.byId(id) }
    }

    public func createCustomer(
        name: String, contact: String?, cardCode: String?
    ) async throws(LoyaltyDataFailure) -> UUID {
        try await translate {
            try await loyalty.createCustomer(name: name, contact: contact, cardCode: cardCode)
        }
    }

    public func redeem(
        customerID: UUID,
        points: Int
    ) async throws(LoyaltyDataFailure) -> Int {
        try await translate { try await loyalty.redeem(customerId: customerID, points: points) }
    }

    private func translate<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws(LoyaltyDataFailure) -> Value {
        do {
            return try await operation()
        } catch let error as EMCoreError {
            throw LoyaltyDataFailure(error)
        } catch {
            throw .unavailable(String(describing: error))
        }
    }
}
