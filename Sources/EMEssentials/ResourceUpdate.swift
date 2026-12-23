/// A snapshot emitted by a long-lived observation.
///
/// A stale update preserves the last authoritative value while making the
/// failure explicit. A missing stale value means the initial snapshot could not
/// be loaded.
public enum ResourceUpdate<
    Value: Sendable,
    Failure: Error & Sendable
>: Sendable {
    case current(Value)
    case stale(Value?, Failure)

    /// Translates one update without changing its freshness state.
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
    /// Maps freshness updates with newest-only buffering and cancels the single
    /// forwarding task when its consumer terminates.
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
