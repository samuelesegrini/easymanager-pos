/// A snapshot emitted by a long-lived observation.
///
/// Stale updates preserve the last authoritative value while making the failure
/// explicit. A missing stale value means the initial snapshot could not be
/// loaded.
public enum ResourceUpdate<
    Value: Sendable,
    Failure: Error & Sendable
>: Sendable {
    case current(Value)
    case stale(Value?, Failure)

    /// Translates one freshness update without changing its freshness state.
    public func map<MappedValue: Sendable, MappedFailure: Error & Sendable>(
        value transformValue: @Sendable (Value) -> MappedValue,
        failure transformFailure: @Sendable (Failure) -> MappedFailure
    ) -> ResourceUpdate<MappedValue, MappedFailure> {
        switch self {
        case .current(let value):
            .current(transformValue(value))
        case .stale(let value, let failure):
            .stale(value.map(transformValue), transformFailure(failure))
        }
    }
}

extension ResourceUpdate: Equatable where Value: Equatable, Failure: Equatable {}

public extension AsyncStream {
    /// Maps a stream of freshness updates while preserving newest-only
    /// buffering and cancelling the single forwarding task with its consumer.
    func mapResourceUpdates<
        Value: Sendable,
        Failure: Error & Sendable,
        MappedValue: Sendable,
        MappedFailure: Error & Sendable
    >(
        value transformValue: @escaping @Sendable (Value) -> MappedValue,
        failure transformFailure: @escaping @Sendable (Failure) -> MappedFailure
    ) -> AsyncStream<ResourceUpdate<MappedValue, MappedFailure>>
    where Element == ResourceUpdate<Value, Failure> {
        let (stream, continuation) = AsyncStream<
            ResourceUpdate<MappedValue, MappedFailure>
        >.makeStream(
            of: ResourceUpdate<MappedValue, MappedFailure>.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let upstream = self
        let pump = Task {
            // No early exit on cancellation: only `next()` in a cancelled task
            // ends the upstream, and leaving the loop would keep it open.
            for await update in upstream {
                continuation.yield(update.map(
                    value: transformValue,
                    failure: transformFailure
                ))
            }
            continuation.finish()
        }
        continuation.onTermination = { @Sendable _ in pump.cancel() }
        return stream
    }
}

/// The coherent floor-state snapshot produced by ``Tables``.
public struct TableSnapshot: Sendable, Equatable {
    public let rooms: [Room]
    public let tables: [TableStatus]

    public init(rooms: [Room], tables: [TableStatus]) {
        self.rooms = rooms
        self.tables = tables
    }
}
