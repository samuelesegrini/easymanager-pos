public import EMEssentials
public import Foundation

/// A coherent snapshot for one kitchen department.
public struct KitchenSnapshot: Sendable, Equatable {
    public let lines: [KitchenLine]

    public init(lines: [KitchenLine]) {
        self.lines = lines
    }
}

/// Stable failures produced by a ``KitchenData`` implementation.
public enum KitchenDataFailure: Error, Sendable, Equatable {
    case unavailable
    case cancelled
    case unauthenticated
    case invalidConfiguration
    case mutationMayHaveCommitted
    case backend(code: String?)

    public var mutationDisposition: MutationDisposition {
        self == .mutationMayHaveCommitted ? .mayHaveCommitted : .notSent
    }
}

public typealias KitchenUpdate = ResourceUpdate<KitchenSnapshot, KitchenDataFailure>

/// The complete persistence seam required by Kitchen Display.
public protocol KitchenData: Sendable {
    func updates(department: String) -> AsyncStream<KitchenUpdate>
    func advance(lineID: UUID, to status: OrderLineStatus) async throws(KitchenDataFailure)
}
