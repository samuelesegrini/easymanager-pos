import Testing
@testable import EMCore
@testable import EMCoreDomain

private enum MappedObservationFailure: Error, Sendable, Equatable {
    case missing

    init(_ error: EMCoreError) {
        switch error {
        case .notFound:
            self = .missing
        default:
            self = .missing
        }
    }
}

@Test func resourceUpdateMapsCurrentValueAndStaleFailure() {
    let current = ResourceUpdate<Int, EMCoreError>.current(2)
    let stale = ResourceUpdate<Int, EMCoreError>.stale(
        nil,
        .notFound(ResourceReference(kind: "order"))
    )

    #expect(
        current.map(value: String.init, failure: MappedObservationFailure.init)
            == .current("2")
    )
    #expect(
        stale.map(value: String.init, failure: MappedObservationFailure.init)
            == .stale(nil, .missing)
    )
}

@Test(.timeLimit(.minutes(1)))
func mappedResourceUpdateStreamCancelsUpstream() async {
    // The cancellation can land at any point of the forwarding loop: one run almost
    // always misses the narrow ones.
    await withTaskGroup(of: Void.self) { group in
        for _ in 0 ..< 1_000 {
            group.addTask {
                let (ended, end) = AsyncStream.makeStream(of: Void.self)
                let (upstream, continuation) = AsyncStream.makeStream(
                    of: ResourceUpdate<Int, EMCoreError>.self
                )
                continuation.onTermination = { @Sendable _ in end.finish() }
                let mapped = upstream.mapResourceUpdates(
                    value: { String($0) },
                    failure: MappedObservationFailure.init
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

private actor SnapshotLoadScript {
    private var results: [Result<Int, EMCoreError>]
    private(set) var calls = 0

    init(_ results: [Result<Int, EMCoreError>]) {
        self.results = results
    }

    func load() throws(EMCoreError) -> Int {
        calls += 1
        guard !results.isEmpty else {
            throw .backend(BackendFailure(operation: "test.exhausted"))
        }
        return try results.removeFirst().get()
    }

    func callCount() -> Int { calls }
}

private actor SubscriptionCancellationProbe {
    private var subscriptions = 0
    private(set) var count = 0
    func subscribed() -> Int {
        subscriptions += 1
        return subscriptions
    }
    func cancelled() { count += 1 }
    func subscriptionCount() -> Int { subscriptions }
    func cancellationCount() -> Int { count }
}

private actor ObservationGate {
    private var isOpen = false
    private var continuation: CheckedContinuation<Void, Never>?

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation = $0 }
    }

    func open() {
        isOpen = true
        continuation?.resume()
        continuation = nil
    }
}

@Test func failedInvalidationReloadReconnectsAndVerifiesWithoutAnotherEvent() async {
    let failure = EMCoreError.connectivity(ConnectivityFailure(disposition: .notSent))
    let loads = SnapshotLoadScript([.success(1), .failure(failure), .success(2)])
    let probe = SubscriptionCancellationProbe()
    let retryGate = ObservationGate()
    let (firstInvalidations, firstContinuation) = AsyncStream.makeStream(
        of: Void.self,
        bufferingPolicy: .bufferingNewest(1)
    )

    let values = await Task { () -> [ResourceUpdate<Int, EMCoreError>] in
        let stream = SnapshotObservation.updates(
            policy: AutoRepairPolicy(
                maximumImmediateAttempts: 2,
                initialDelay: .milliseconds(1),
                maximumDelay: .milliseconds(1)
            ),
            subscribe: {
                let subscription = await probe.subscribed()
                if subscription == 1 {
                    return SnapshotInvalidationSubscription(
                        invalidations: firstInvalidations,
                        cancel: {
                            firstContinuation.finish()
                            await probe.cancelled()
                        }
                    )
                }

                let (invalidations, continuation) = AsyncStream.makeStream(of: Void.self)
                return SnapshotInvalidationSubscription(
                    invalidations: invalidations,
                    cancel: {
                        continuation.finish()
                        await probe.cancelled()
                    }
                )
            },
            load: {
                () async throws(EMCoreError) -> Int in
                try await loads.load()
            },
            sleep: { _ in await retryGate.wait() },
            jitter: { $0 }
        )
        var iterator = stream.makeAsyncIterator()
        var values: [ResourceUpdate<Int, EMCoreError>] = []
        if let initial = await iterator.next() { values.append(initial) }
        firstContinuation.yield(())
        if let stale = await iterator.next() { values.append(stale) }
        await retryGate.open()
        if let repaired = await iterator.next() { values.append(repaired) }
        return values
    }.value

    #expect(values == [.current(1), .stale(1, failure), .current(2)])
    let loadCount = await loads.callCount()
    let cancellationCount = await probe.cancellationCount()
    #expect(loadCount == 3)
    #expect(cancellationCount >= 1)
}

@Test func burstInvalidationsAreCoalescedToOneBufferedReload() async {
    let loads = SnapshotLoadScript([.success(1), .success(2)])
    let reloadGate = ObservationGate()
    let values = await Task { () -> [ResourceUpdate<Int, EMCoreError>] in
        let stream = SnapshotObservation.updates(
            policy: AutoRepairPolicy(maximumImmediateAttempts: 0),
            subscribe: {
                let (invalidations, continuation) = AsyncStream.makeStream(
                    of: Void.self,
                    bufferingPolicy: .bufferingNewest(1)
                )
                for _ in 0 ..< 50 { continuation.yield(()) }
                return SnapshotInvalidationSubscription(
                    invalidations: invalidations,
                    cancel: { continuation.finish() }
                )
            },
            load: {
                () async throws(EMCoreError) -> Int in
                let value = try await loads.load()
                if value == 2 { await reloadGate.wait() }
                return value
            },
            sleep: { _ in },
            jitter: { $0 }
        )
        var iterator = stream.makeAsyncIterator()
        var values: [ResourceUpdate<Int, EMCoreError>] = []
        if let initial = await iterator.next() { values.append(initial) }
        await reloadGate.open()
        if let reloaded = await iterator.next() { values.append(reloaded) }
        return values
    }.value

    #expect(values == [.current(1), .current(2)])
    let loadCount = await loads.callCount()
    #expect(loadCount == 2)
}

@Test(.timeLimit(.minutes(1)))
func cancellingObservationCleansUpItsSubscription() async {
    let probe = SubscriptionCancellationProbe()
    let stream = SnapshotObservation.updates(
        subscribe: {
            _ = await probe.subscribed()
            let (invalidations, continuation) = AsyncStream.makeStream(of: Void.self)
            return SnapshotInvalidationSubscription(
                invalidations: invalidations,
                cancel: {
                    continuation.finish()
                    await probe.cancelled()
                }
            )
        },
        load: { 1 },
        sleep: { _ in },
        jitter: { $0 }
    )
    let consumer = Task {
        for await _ in stream {}
    }

    while await probe.subscriptionCount() == 0, !Task.isCancelled {
        await Task.yield()
    }
    consumer.cancel()
    _ = await consumer.value
    while await probe.cancellationCount() == 0, !Task.isCancelled {
        await Task.yield()
    }

    let cancellationCount = await probe.cancellationCount()
    #expect(cancellationCount == 1)
}
