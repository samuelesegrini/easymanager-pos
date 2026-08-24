internal import Foundation

/// One lifecycle-safe invalidation source owned by an observation adapter.
package struct SnapshotInvalidationSubscription: Sendable {
    package let invalidations: AsyncStream<Void>
    package let cancel: @Sendable () async -> Void

    package init(
        invalidations: AsyncStream<Void>,
        cancel: @escaping @Sendable () async -> Void
    ) {
        self.invalidations = invalidations
        self.cancel = cancel
    }
}

/// Vendor-neutral snapshot observation state machine.
///
/// The subscription is established before the initial load, invalidations are
/// newest-value buffered by adapters, and a failed reload leaves the current
/// subscription before reconnecting and verifying with a fresh snapshot.
package enum SnapshotObservation {
    package static func updates<Value: Sendable>(
        policy: AutoRepairPolicy = .standard,
        subscribe: @escaping @Sendable () async throws(EMCoreError)
            -> SnapshotInvalidationSubscription,
        load: @escaping @Sendable () async throws(EMCoreError) -> Value,
        sleep: @escaping @Sendable (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        },
        jitter: @escaping @Sendable (Duration) -> Duration = RepairBackoff.jitter
    ) -> AsyncStream<ResourceUpdate<Value, EMCoreError>> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: ResourceUpdate<Value, EMCoreError>.self,
            bufferingPolicy: .bufferingNewest(1)
        )

        let pump = Task {
            var lastValue: Value?
            var reconnectAttempt = 0
            var delay = policy.initialDelay

            observation: while !Task.isCancelled {
                var subscription: SnapshotInvalidationSubscription?
                do {
                    let connected = try await subscribe()
                    subscription = connected

                    let initial = try await load()
                    lastValue = initial
                    continuation.yield(.current(initial))
                    reconnectAttempt = 0
                    delay = policy.initialDelay

                    for await _ in connected.invalidations {
                        guard !Task.isCancelled else { break }
                        let value = try await load()
                        lastValue = value
                        continuation.yield(.current(value))
                    }

                    await connected.cancel()
                    subscription = nil
                    guard !Task.isCancelled else { break observation }
                    throw EMCoreError.connectivity(ConnectivityFailure(
                        disposition: .notSent,
                        diagnosticCode: "observation-ended"
                    ))
                } catch let failure as EMCoreError {
                    if let subscription { await subscription.cancel() }
                    guard !Task.isCancelled else { break observation }

                    continuation.yield(.stale(lastValue, failure))
                    guard failure.suggestedRepair == .waitForConnectivity,
                          policy.maximumImmediateAttempts > 0 else {
                        break observation
                    }

                    reconnectAttempt += 1
                    let wait: Duration
                    if reconnectAttempt <= policy.maximumImmediateAttempts {
                        wait = jitter(delay)
                        delay = min(max(.milliseconds(1), delay * 2), policy.maximumDelay)
                    } else {
                        // Long-lived observation stays useful after its immediate
                        // repair budget, but retries only at the capped cadence.
                        wait = jitter(policy.maximumDelay)
                    }

                    if wait > .zero {
                        do {
                            try await sleep(wait)
                        } catch {
                            break observation
                        }
                    }
                } catch {
                    if let subscription { await subscription.cancel() }
                    guard !Task.isCancelled else { break observation }
                    continuation.yield(.stale(
                        lastValue,
                        .backend(BackendFailure(
                            operation: "observation",
                            diagnosticCode: String(reflecting: type(of: error))
                        ))
                    ))
                    break observation
                }
            }

            continuation.finish()
        }

        continuation.onTermination = { @Sendable _ in pump.cancel() }
        return stream
    }
}
