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
    /// The line is no longer in the status the station was looking at.
    case lineChanged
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
    /// Takes back a tap made by mistake: the line returns from `current` to
    /// `previous`.
    ///
    /// A backend should write only if the line is still in `current`, and throw
    /// ``KitchenDataFailure/lineChanged`` otherwise: another station may have
    /// moved it in the meantime.
    func revert(
        lineID: UUID, from current: OrderLineStatus, to previous: OrderLineStatus
    ) async throws(KitchenDataFailure)
}

public extension KitchenData {
    /// Backends written before 0.3.0 write the previous status without checking
    /// the current one.
    func revert(
        lineID: UUID, from current: OrderLineStatus, to previous: OrderLineStatus
    ) async throws(KitchenDataFailure) {
        try await advance(lineID: lineID, to: previous)
    }
}
