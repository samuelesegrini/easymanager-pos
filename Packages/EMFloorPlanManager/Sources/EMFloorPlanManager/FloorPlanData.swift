public import EMCore

/// A coherent feature snapshot; consumers never coordinate rooms and tables.
public struct FloorPlanSnapshot: Sendable, Equatable {
    public let rooms: [Room]
    public let tables: [TableStatus]

    public init(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        self.tables = tables
    }
}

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

/// Freshness-aware floor-plan updates.
public enum FloorPlanUpdate: Sendable, Equatable {
    case current(FloorPlanSnapshot)
    case stale(FloorPlanSnapshot?, FloorPlanDataFailure)
}

/// Persistence seam owned by the floor-plan feature.
public protocol FloorPlanData: Sendable {
    func updates() -> AsyncStream<FloorPlanUpdate>
}

extension Tables: FloorPlanData {
    public func updates() -> AsyncStream<FloorPlanUpdate> {
        let upstream = floorUpdates()
        let (stream, continuation) = AsyncStream.makeStream(
            of: FloorPlanUpdate.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let pump = Task {
            for await update in upstream {
                switch update {
                case .current(let snapshot):
                    continuation.yield(.current(FloorPlanSnapshot(
                        rooms: snapshot.rooms,
                        tables: snapshot.tables
                    )))
                case .stale(let snapshot, let failure):
                    continuation.yield(.stale(
                        snapshot.map { FloorPlanSnapshot(rooms: $0.rooms, tables: $0.tables) },
                        FloorPlanDataFailure(failure)
                    ))
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { @Sendable _ in pump.cancel() }
        return stream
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
