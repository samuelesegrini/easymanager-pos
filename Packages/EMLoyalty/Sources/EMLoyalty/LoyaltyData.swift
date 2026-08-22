public import Foundation
public import EMCore

public enum LoyaltyDataFailure: Error, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String)
    case rejected(String)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .forbidden:
            self = .rejected("forbidden")
        default:
            self = .unavailable(String(describing: error))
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
