public enum ConfigurationFailure: Error, Sendable, Equatable {
    case missingPublicKey
    case unsupportedEndpointScheme
    case missingEndpointHost
}

public enum MutationDisposition: Sendable, Equatable {
    case notSent
    case mayHaveCommitted
}

public struct ConnectivityFailure: Error, Sendable, Equatable {
    public let disposition: MutationDisposition
    public let diagnosticCode: String?

    public init(disposition: MutationDisposition, diagnosticCode: String? = nil) {
        self.disposition = disposition
        self.diagnosticCode = diagnosticCode
    }
}

public struct ValidationFailure: Error, Sendable, Equatable {
    public let field: String?
    public let diagnosticCode: String

    public init(field: String? = nil, diagnosticCode: String) {
        self.field = field
        self.diagnosticCode = diagnosticCode
    }
}

public struct ResourceReference: Error, Sendable, Equatable {
    public let kind: String
    public let id: String?

    public init(kind: String, id: String? = nil) {
        self.kind = kind
        self.id = id
    }
}

public struct ConflictFailure: Error, Sendable, Equatable {
    public let diagnosticCode: String

    public init(diagnosticCode: String) {
        self.diagnosticCode = diagnosticCode
    }
}

public struct ResponseFailure: Error, Sendable, Equatable {
    public let diagnosticCode: String

    public init(diagnosticCode: String) {
        self.diagnosticCode = diagnosticCode
    }
}

public struct BackendFailure: Error, Sendable, Equatable {
    public let operation: String
    public let diagnosticCode: String?

    public init(operation: String, diagnosticCode: String? = nil) {
        self.operation = operation
        self.diagnosticCode = diagnosticCode
    }
}

/// Stable failures exposed by EMCore's public interface.
///
/// Vendor error values are translated into this vocabulary before crossing the
/// public seam. Feature packages may translate it further into their own domain
/// failures and presentation text.
public enum EMCoreError: Error, Sendable, Equatable {
    case configuration(ConfigurationFailure)
    /// The caller cancelled the operation. For mutations, the disposition says
    /// whether the remote outcome may still need reconciliation.
    case cancelled(MutationDisposition)
    case unauthenticated
    case forbidden
    case validation(ValidationFailure)
    case notFound(ResourceReference)
    case conflict(ConflictFailure)
    case connectivity(ConnectivityFailure)
    case invalidResponse(ResponseFailure)
    case backend(BackendFailure)
}

package func captureEMCoreResult<Value: Sendable>(
    _ operation: @escaping @Sendable () async throws(EMCoreError) -> Value
) async -> Result<Value, EMCoreError> {
    do {
        return .success(try await operation())
    } catch {
        return .failure(error)
    }
}
