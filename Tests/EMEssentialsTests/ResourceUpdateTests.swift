import Testing
import EMEssentials

private enum ExampleFailure: Error, Sendable, Equatable {
    case unavailable
}

@Test("Mapping preserves current freshness")
func mapPreservesCurrentFreshness() {
    let update = ResourceUpdate<Int, ExampleFailure>.current(21)

    let mapped = update.map(value: { $0 * 2 }, failure: { $0 })

    #expect(mapped == .current(42))
}

@Test("Mapping preserves a stale value and translates its failure")
func mapPreservesStaleValueAndFailure() {
    let update = ResourceUpdate<Int, ExampleFailure>.stale(21, .unavailable)

    let mapped = update.map(value: { String($0) }, failure: { _ in ExampleFailure.unavailable })

    #expect(mapped == .stale("21", .unavailable))
}

@Test("A mapped stream forwards updates through the public freshness interface")
func mappedStreamForwardsUpdates() async {
    let source = AsyncStream<ResourceUpdate<Int, ExampleFailure>> { continuation in
        continuation.yield(.current(7))
        continuation.finish()
    }
    let mapped = source.mapResourceUpdates(value: { $0 * 3 }, failure: { $0 })

    var iterator = mapped.makeAsyncIterator()

    #expect(await iterator.next() == .current(21))
    #expect(await iterator.next() == nil)
}

@Test("Cancelling a mapped stream always ends the upstream", .timeLimit(.minutes(1)))
func cancellingMappedStreamEndsUpstream() async {
    // The cancellation can land at any point of the forwarding loop: one run almost
    // always misses the narrow ones.
    await withTaskGroup(of: Void.self) { group in
        for _ in 0 ..< 1_000 {
            group.addTask {
                let (ended, end) = AsyncStream.makeStream(of: Void.self)
                let (upstream, continuation) = AsyncStream.makeStream(
                    of: ResourceUpdate<Int, ExampleFailure>.self
                )
                continuation.onTermination = { @Sendable _ in end.finish() }
                let mapped = upstream.mapResourceUpdates(
                    value: { String($0) },
                    failure: { $0 }
                )
                let consumer = Task {
                    for await _ in mapped {}
                }

                continuation.yield(.current(1))
                consumer.cancel()
                await consumer.value
                for await _ in ended {}
                // Without this the upstream could end because nobody holds it.
                withExtendedLifetime(upstream) {}
            }
        }
    }
}
