internal import EMCoreDomain
public import Foundation

/// How the live client persists its authentication session.
public enum SessionPersistence: Sendable, Equatable {
    /// Persist the session using the platform storage selected by the live adapter.
    case persistent
    /// Keep the session in memory for tests, previews, and short-lived processes.
    case memory
}

/// Explicit configuration for EMCore's live implementation.
///
/// The host owns environment and bundle lookup. EMCore receives resolved values
/// and never reads process-global configuration while composing a client.
public struct EMCoreConfiguration: Sendable, Equatable {
    public let endpoint: URL
    public let publicKey: String
    public let sessionPersistence: SessionPersistence

    public init(
        endpoint: URL,
        publicKey: String,
        sessionPersistence: SessionPersistence = .persistent
    ) {
        self.endpoint = endpoint
        self.publicKey = publicKey
        self.sessionPersistence = sessionPersistence
    }

    func validate() throws(EMCoreError) {
        guard !publicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .configuration(.missingPublicKey)
        }
        guard let scheme = endpoint.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            throw .configuration(.unsupportedEndpointScheme)
        }
        guard endpoint.host() != nil else {
            throw .configuration(.missingEndpointHost)
        }
    }
}
