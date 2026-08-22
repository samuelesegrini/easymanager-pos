/// A snapshot emitted by a long-lived EMCore observation.
///
/// Stale updates preserve the last authoritative value while making the failure
/// explicit. A missing stale value means the initial snapshot could not be
/// loaded.
public enum ResourceUpdate<Value: Sendable>: Sendable {
    case current(Value)
    case stale(Value?, EMCoreError)
}

extension ResourceUpdate: Equatable where Value: Equatable {}

/// The coherent floor-state snapshot produced by ``Tables``.
public struct TableSnapshot: Sendable, Equatable {
    public let rooms: [Room]
    public let tables: [TableStatus]

    public init(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        self.tables = tables
    }
}
