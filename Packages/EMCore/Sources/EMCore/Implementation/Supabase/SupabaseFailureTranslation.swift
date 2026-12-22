internal import EMCoreDomain
internal import Foundation
internal import Supabase

enum SupabaseFailureTranslation {
    static func result<Value>(
        _ body: () async throws(EMCoreError) -> Value
    ) async -> Result<Value, EMCoreError> {
        do {
            return .success(try await body())
        } catch {
            return .failure(error)
        }
    }

    static func call<Value>(
        operation: String,
        disposition: MutationDisposition = .notSent,
        _ body: () async throws -> Value
    ) async throws(EMCoreError) -> Value {
        guard !Task.isCancelled else {
            throw .cancelled(.notSent)
        }
        do {
            return try await body()
        } catch let failure as EMCoreError {
            throw failure
        } catch {
            throw translate(error, operation: operation, disposition: disposition)
        }
    }

    /// Executes an idempotent read with bounded connectivity repair.
    static func read<Value>(
        operation: String,
        policy: AutoRepairPolicy = .standard,
        sleep: @escaping @Sendable (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        },
        jitter: @escaping @Sendable (Duration) -> Duration = RepairBackoff.jitter,
        refreshSession: (@Sendable () async throws(EMCoreError) -> Void)? = nil,
        _ body: () async throws -> Value
    ) async throws(EMCoreError) -> Value {
        var delay = policy.initialDelay
        var connectivityAttempts = 0
        var didRefreshSession = false

        while true {
            do {
                return try await call(operation: operation, body)
            } catch {
                let failure = error

                if failure == .unauthenticated,
                   !didRefreshSession,
                   let refreshSession {
                    didRefreshSession = true
                    try await refreshSession()
                    continue
                }

                guard case .connectivity(let detail) = failure,
                      detail.disposition == .notSent,
                      // Chi ha già aspettato una risposta non aspetta altre tre volte.
                      detail.diagnosticCode != String(URLError.Code.timedOut.rawValue),
                      connectivityAttempts < policy.maximumImmediateAttempts else {
                    throw failure
                }

                connectivityAttempts += 1
                logger.info(
                    "safe read repair operation=\(operation, privacy: .public) attempt=\(connectivityAttempts)"
                )
                let wait = jitter(delay)
                if wait > .zero {
                    do {
                        try await sleep(wait)
                    } catch {
                        throw .cancelled(.notSent)
                    }
                }
                delay = min(max(.milliseconds(1), delay * 2), policy.maximumDelay)
            }
        }
    }

    /// Executes a live read and repairs one expired authenticated session before
    /// verifying the original operation again.
    static func read<Value>(
        client: SupabaseClient,
        operation: String,
        policy: AutoRepairPolicy = .standard,
        _ body: () async throws -> Value
    ) async throws(EMCoreError) -> Value {
        let refresh: @Sendable () async throws(EMCoreError) -> Void = {
            try await refreshSession(client: client)
        }
        return try await read(
            operation: operation,
            policy: policy,
            refreshSession: refresh,
            body
        )
    }

    private static func refreshSession(
        client: SupabaseClient
    ) async throws(EMCoreError) {
        _ = try await call(operation: "authentication.refresh") {
            try await client.auth.refreshSession()
        }
    }

    /// Una funzione risponde con un codice solo quando la domanda non era
    /// valida: gli esiti, anche brutti, sono dei 200.
    static func functionFailure(status: Int, body: Data, operation: String) -> EMCoreError {
        let message = (try? JSONDecoder().decode([String: String].self, from: body))?["error"]
        return switch (status, message) {
        case (401, _): .unauthenticated
        case (403, _): .forbidden
        case (_, let message?): .validation(ValidationFailure(diagnosticCode: message))
        default: .backend(BackendFailure(operation: operation, diagnosticCode: "HTTP \(status)"))
        }
    }

    static func translate(
        _ error: any Error,
        operation: String,
        disposition: MutationDisposition
    ) -> EMCoreError {
        if error is CancellationError {
            return .cancelled(disposition)
        }

        if error is AuthError {
            return .unauthenticated
        }

        if let error = error as? PostgrestError {
            switch error.code {
            case "PGRST301":
                return .unauthenticated
            case "42501":
                return .forbidden
            case "23505":
                return .conflict(ConflictFailure(diagnosticCode: error.code ?? "conflict"))
            case "PGRST116":
                return .notFound(ResourceReference(kind: operation))
            case let code? where code.hasPrefix("22") || code == "23503" || code == "23514":
                return .validation(ValidationFailure(diagnosticCode: code))
            default:
                return .backend(
                    BackendFailure(operation: operation, diagnosticCode: error.code)
                )
            }
        }

        if case .httpError(let code, let data)? = error as? FunctionsError {
            return functionFailure(status: code, body: data, operation: operation)
        }

        if let urlError = error as? URLError {
            return .connectivity(
                ConnectivityFailure(
                    disposition: disposition,
                    diagnosticCode: String(urlError.errorCode)
                )
            )
        }

        if let decodingError = error as? DecodingError {
            let diagnosticCode = switch decodingError {
            case .dataCorrupted: "data-corrupted"
            case .keyNotFound: "key-not-found"
            case .typeMismatch: "type-mismatch"
            case .valueNotFound: "value-not-found"
            @unknown default: "decoding"
            }
            return .invalidResponse(ResponseFailure(diagnosticCode: diagnosticCode))
        }

        let cocoaError = error as NSError
        if cocoaError.domain == NSURLErrorDomain {
            return .connectivity(
                ConnectivityFailure(
                    disposition: disposition,
                    diagnosticCode: String(cocoaError.code)
                )
            )
        }

        return .backend(
            BackendFailure(operation: operation, diagnosticCode: String(reflecting: type(of: error)))
        )
    }
}
