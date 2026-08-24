public import EMEssentials

/// A coherent, backend-neutral floor-plan snapshot.
public struct FloorPlanSnapshot: Sendable, Equatable {
    public let rooms: [Room]
    public let tables: [FloorTable]

    public init(rooms: [Room], tables: [FloorTable]) {
        self.rooms = rooms
        self.tables = tables
    }
}

/// Stable failures produced by a ``FloorPlanData`` implementation.
public enum FloorPlanDataFailure: Error, Sendable, Equatable {
    case unavailable
    case cancelled
    case unauthenticated
    case invalidConfiguration
    case backend(code: String?)

    public var mutationDisposition: MutationDisposition { .notSent }
}

public typealias FloorPlanUpdate = ResourceUpdate<FloorPlanSnapshot, FloorPlanDataFailure>

/// The complete persistence seam required by the floor-plan engine.
public protocol FloorPlanData: Sendable {
    func updates() -> AsyncStream<FloorPlanUpdate>
}
