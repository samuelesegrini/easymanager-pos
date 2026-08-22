public import Foundation
public import EMCore

/// A coherent snapshot for one kitchen department.
public struct KitchenSnapshot: Sendable, Equatable {
    public let lines: [KitchenLine]

    public init(lines: [KitchenLine]) {
        self.lines = lines
    }
}

/// Stable failures owned and presented by Kitchen Display.
public enum KitchenDataFailure: Error, Sendable, Equatable {
    case unavailable
    case cancelled
    case unauthenticated
    case invalidConfiguration
    case mutationMayHaveCommitted
    case backend(code: String?)

    public var displayMessage: String {
        switch self {
        case .unavailable:
            "Aggiornamento cucina non disponibile."
        case .cancelled:
            "Aggiornamento cucina annullato."
        case .unauthenticated:
            "Sessione scaduta: accedi di nuovo."
        case .invalidConfiguration:
            "Kitchen Display non configurato."
        case .mutationMayHaveCommitted:
            "Esito incerto: verifica lo stato della riga prima di riprovare."
        case .backend:
            "Aggiornamento cucina non riuscito."
        }
    }
}

/// Freshness-aware kitchen updates.
public enum KitchenUpdate: Sendable, Equatable {
    case current(KitchenSnapshot)
    case stale(KitchenSnapshot?, KitchenDataFailure)
}

/// Persistence seam owned by Kitchen Display.
public protocol KitchenData: Sendable {
    func updates(department: String) -> AsyncStream<KitchenUpdate>
    func advance(lineID: UUID, to status: OrderLineStatus) async throws(KitchenDataFailure)
}

extension Kitchen: KitchenData {
    public func updates(department: String) -> AsyncStream<KitchenUpdate> {
        let upstream = lineUpdates(department: department)
        let (stream, continuation) = AsyncStream.makeStream(
            of: KitchenUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let pump = Task {
            for await update in upstream {
                switch update {
                case .current(let lines):
                    continuation.yield(.current(KitchenSnapshot(lines: lines)))
                case .stale(let lines, let failure):
                    continuation.yield(.stale(
                        lines.map(KitchenSnapshot.init(lines:)),
                        KitchenDataFailure(failure)
                    ))
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { @Sendable _ in pump.cancel() }
        return stream
    }

    public func advance(
        lineID: UUID,
        to status: OrderLineStatus
    ) async throws(KitchenDataFailure) {
        do {
            try await advance(lineID, to: status)
        } catch {
            throw KitchenDataFailure(error)
        }
    }
}

extension KitchenDataFailure {
    init(_ failure: EMCoreError) {
        switch failure {
        case .connectivity(let detail) where detail.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted
        case .connectivity:
            self = .unavailable
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted
        case .cancelled(.notSent):
            self = .cancelled
        case .unauthenticated:
            self = .unauthenticated
        case .configuration:
            self = .invalidConfiguration
        case .backend(let detail):
            self = .backend(code: detail.diagnosticCode)
        case .forbidden, .validation, .notFound, .conflict, .invalidResponse:
            self = .backend(code: nil)
        }
    }
}
