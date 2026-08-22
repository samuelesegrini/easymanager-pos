public import EMCore

/// The coherent floor snapshot shared with EMCore's Tables module.
public typealias FloorPlanSnapshot = TableSnapshot

/// Stable floor-plan failures owned and presented by this feature.
public enum FloorPlanDataFailure: Error, Sendable, Equatable {
    case unavailable
    case cancelled
    case unauthenticated
    case invalidConfiguration
    case backend(code: String?)

    public var displayMessage: String {
        switch self {
        case .unavailable:
            "Sala non aggiornata: connessione non disponibile."
        case .cancelled:
            "Aggiornamento sala annullato."
        case .unauthenticated:
            "Sessione scaduta: accedi di nuovo per aggiornare la sala."
        case .invalidConfiguration:
            "Aggiornamento sala non configurato."
        case .backend:
            "Sala temporaneamente non aggiornata."
        }
    }
}

/// Freshness-aware floor-plan updates with feature-owned failures.
public typealias FloorPlanUpdate = ResourceUpdate<
    FloorPlanSnapshot,
    FloorPlanDataFailure
>

/// Persistence seam owned by the floor-plan feature.
public protocol FloorPlanData: Sendable {
    func updates() -> AsyncStream<FloorPlanUpdate>
}

extension Tables: FloorPlanData {
    public func updates() -> AsyncStream<FloorPlanUpdate> {
        floorUpdates().mapResourceUpdates(
            value: { $0 },
            failure: FloorPlanDataFailure.init
        )
    }
}

private extension FloorPlanDataFailure {
    init(_ failure: EMCoreError) {
        switch failure {
        case .connectivity:
            self = .unavailable
        case .cancelled:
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
