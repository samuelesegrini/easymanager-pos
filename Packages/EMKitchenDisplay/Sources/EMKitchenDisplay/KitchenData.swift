public import EMDesignSystem
public import Foundation
public import EMCoreDomain

/// A coherent snapshot for one kitchen department.
public struct KitchenSnapshot: Sendable, Equatable {
    public let lines: [KitchenLine]

    public init(lines: [KitchenLine]) {
        self.lines = lines
    }
}

/// Stable failures owned and presented by Kitchen Display.
public enum KitchenDataFailure: FallimentoLeggibile, Sendable, Equatable {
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

/// Freshness-aware kitchen updates with feature-owned failures.
public typealias KitchenUpdate = ResourceUpdate<KitchenSnapshot, KitchenDataFailure>

/// Persistence seam owned by Kitchen Display.
public protocol KitchenData: Sendable {
    func updates(department: String) -> AsyncStream<KitchenUpdate>
    func advance(lineID: UUID, to status: OrderLineStatus) async throws(KitchenDataFailure)
}

/// EMCore adapter for the feature-owned kitchen seam.
///
/// Written out rather than conformed retroactively: the adapter names the one
/// EMCore module it needs, and a second persistence implements the same
/// protocol without EMCore in the picture at all.
public struct EMCoreKitchenData: KitchenData {
    private let kitchen: Kitchen

    public init(kitchen: Kitchen) {
        self.kitchen = kitchen
    }

    public func updates(department: String) -> AsyncStream<KitchenUpdate> {
        kitchen.lineUpdates(department: department).mapResourceUpdates(
            value: KitchenSnapshot.init(lines:),
            failure: KitchenDataFailure.init
        )
    }

    public func advance(
        lineID: UUID,
        to status: OrderLineStatus
    ) async throws(KitchenDataFailure) {
        do {
            try await kitchen.advance(lineID, to: status)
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
