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
    /// Everything the venue knows about a customer, as JSON text to hand over.
    func exportCustomer(id: UUID) async throws(LoyaltyDataFailure) -> String
    /// Removes a customer's personal data for good, keeping past bills intact.
    ///
    /// Throw `.backend("EMDEB")` while the customer still owes money and
    /// `.backend("EMPRE")` while a future reservation needs the name.
    func eraseCustomer(id: UUID) async throws(LoyaltyDataFailure)
    /// What the venue remembers about a customer; `nil` if they no longer exist.
    func profile(customerID: UUID) async throws(LoyaltyDataFailure) -> CustomerProfile?
    /// Writes the note, tags and allergies of a customer.
    ///
    /// Allergies are health data. `consent` says the customer has just agreed to
    /// have them recorded; throw `.backend("EMCON")` for a new text without it.
    /// An empty text must delete the allergies together with their consent.
    func saveProfile(
        customerID: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) async throws(LoyaltyDataFailure)
}

public extension LoyaltyData {
    // Existing conformances keep compiling, and say so when asked.
    func exportCustomer(id: UUID) async throws(LoyaltyDataFailure) -> String {
        throw .rejected("unsupported")
    }

    func eraseCustomer(id: UUID) async throws(LoyaltyDataFailure) {
        throw .rejected("unsupported")
    }

    func profile(customerID: UUID) async throws(LoyaltyDataFailure) -> CustomerProfile? {
        throw .rejected("unsupported")
    }

    func saveProfile(
        customerID: UUID, note: String, tags: [String], allergies: String, consent: Bool
    ) async throws(LoyaltyDataFailure) {
        throw .rejected("unsupported")
    }
}
