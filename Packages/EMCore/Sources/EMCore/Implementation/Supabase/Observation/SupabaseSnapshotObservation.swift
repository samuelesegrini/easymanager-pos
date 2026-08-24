internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// Adapts one or more vendor channels to the shared snapshot state machine.
enum SupabaseSnapshotObservation {
    static func updates<Value: Sendable>(
        client: SupabaseClient,
        tables: [String],
        policy: AutoRepairPolicy = .standard,
        load: @escaping @Sendable () async throws(EMCoreError) -> Value
    ) -> AsyncStream<ResourceUpdate<Value, EMCoreError>> {
        SnapshotObservation.updates(
            policy: policy,
            subscribe: {
                () async throws(EMCoreError) -> SnapshotInvalidationSubscription in
                try await makeSubscription(client: client, tables: tables)
            },
            load: load
        )
    }

    private static func makeSubscription(
        client: SupabaseClient,
        tables: [String]
    ) async throws(EMCoreError) -> SnapshotInvalidationSubscription {
        guard !tables.isEmpty else {
            throw .validation(ValidationFailure(diagnosticCode: "observation-tables"))
        }

        var observers: [RealtimeObserver] = []
        var streams: [AsyncStream<TableChange>] = []
        do {
            for table in tables {
                let observer = RealtimeObserver(client: client)
                streams.append(try await observer.changes(table: table))
                observers.append(observer)
            }
        } catch {
            for observer in observers { await observer.stop() }
            throw error
        }

        let (invalidations, continuation) = AsyncStream.makeStream(
            of: Void.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let pumps = streams.map { stream in
            Task {
                for await _ in stream {
                    continuation.yield(())
                }
            }
        }
        let completion = Task {
            for pump in pumps { await pump.value }
            continuation.finish()
        }
        let cancellation = SupabaseInvalidationCancellation(
            observers: observers,
            pumps: pumps,
            completion: completion,
            continuation: continuation
        )

        return SnapshotInvalidationSubscription(
            invalidations: invalidations,
            cancel: { await cancellation.cancel() }
        )
    }
}

private actor SupabaseInvalidationCancellation {
    private let observers: [RealtimeObserver]
    private let pumps: [Task<Void, Never>]
    private let completion: Task<Void, Never>
    private let continuation: AsyncStream<Void>.Continuation
    private var isCancelled = false

    init(
        observers: [RealtimeObserver],
        pumps: [Task<Void, Never>],
        completion: Task<Void, Never>,
        continuation: AsyncStream<Void>.Continuation
    ) {
        self.observers = observers
        self.pumps = pumps
        self.completion = completion
        self.continuation = continuation
    }

    func cancel() async {
        guard !isCancelled else { return }
        isCancelled = true
        pumps.forEach { $0.cancel() }
        for observer in observers { await observer.stop() }
        continuation.finish()
        await completion.value
    }
}
