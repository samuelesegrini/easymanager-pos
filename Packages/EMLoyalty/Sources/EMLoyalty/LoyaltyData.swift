public import EMEssentials
public import Foundation

/// Stable failures produced by a ``LoyaltyData`` implementation.
public enum LoyaltyDataFailure: Error, Sendable, Equatable {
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
}

/// Loyalty reads and mutations, independent of a database SDK.
public protocol LoyaltyData: Sendable {
    func overview() async throws(LoyaltyDataFailure) -> LoyaltyOverview
    func settings() async throws(LoyaltyDataFailure) -> LoyaltySettings
    func saveSettings(centsPerPoint: Int, pointValueCents: Int) async throws(LoyaltyDataFailure)
    func byCard(_ code: String) async throws(LoyaltyDataFailure) -> CustomerPoints?
    func byID(_ id: UUID) async throws(LoyaltyDataFailure) -> CustomerPoints?
    func createCustomer(
        name: String, contact: String?, cardCode: String?
    ) async throws(LoyaltyDataFailure) -> UUID
    func redeem(customerID: UUID, points: Int) async throws(LoyaltyDataFailure) -> Int
}
