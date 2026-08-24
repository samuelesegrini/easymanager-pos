import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

private actor CancellationGate {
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

private actor ReadRepairScript {
    private var results: [Result<Int, EMCoreError>]
    private var attempts = 0

    init(_ results: [Result<Int, EMCoreError>]) { self.results = results }

    func next() throws(EMCoreError) -> Int {
        attempts += 1
        return try results.removeFirst().get()
    }

    func count() -> Int { attempts }
}

private actor SessionRepairProbe {
    private var repairs = 0

    func repair() {
        repairs += 1
    }

    func count() -> Int { repairs }
}

@Suite("Typed failure translation")
struct SupabaseFailureTranslationTests {
    @Test("Query cancellation is reported as definitely not sent")
    func queryCancellation() {
        let error = SupabaseFailureTranslation.translate(
            CancellationError(),
            operation: "menu.items",
            disposition: .notSent
        )

        #expect(error == .cancelled(.notSent))
    }

    @Test("Mutation cancellation preserves uncertain commit state")
    func mutationCancellation() {
        let error = SupabaseFailureTranslation.translate(
            CancellationError(),
            operation: "checkout.recordPayment",
            disposition: .mayHaveCommitted
        )

        #expect(error == .cancelled(.mayHaveCommitted))
    }

    @Test("A mutation cancelled before dispatch is definitely not sent")
    func mutationCancelledBeforeDispatch() async {
        let gate = CancellationGate()
        let task = Task { () -> Result<Void, EMCoreError> in
            await gate.wait()
            do {
                _ = try await SupabaseFailureTranslation.call(
                    operation: "checkout.recordPayment",
                    disposition: .mayHaveCommitted
                ) {
                    Issue.record("A pre-cancelled mutation must not reach its transport")
                }
                return .success(())
            } catch let error as EMCoreError {
                return .failure(error)
            } catch {
                Issue.record("Unexpected untyped error: \(error)")
                return .failure(.backend(BackendFailure(operation: "test")))
            }
        }
        task.cancel()
        await gate.open()

        switch await task.value {
        case .failure(let error):
            #expect(error == .cancelled(.notSent))
        case .success:
            Issue.record("A pre-cancelled mutation unexpectedly succeeded")
        }
    }

    @Test("A decoding failure is an invalid response")
    func decodingFailure() {
        let error = SupabaseFailureTranslation.translate(
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "fixture")),
            operation: "menu.items",
            disposition: .notSent
        )

        #expect(error == .invalidResponse(ResponseFailure(diagnosticCode: "data-corrupted")))
    }

    @Test("Idempotent reads repair connectivity within a bounded budget")
    func readRepair() async throws {
        let unavailable = EMCoreError.connectivity(ConnectivityFailure(disposition: .notSent))
        let script = ReadRepairScript([.failure(unavailable), .success(42)])

        let value = try await SupabaseFailureTranslation.read(
            operation: "menu.items",
            policy: AutoRepairPolicy(
                maximumImmediateAttempts: 2,
                initialDelay: .zero,
                maximumDelay: .zero
            ),
            sleep: { _ in },
            jitter: { $0 }
        ) {
            try await script.next()
        }

        #expect(value == 42)
        let attempts = await script.count()
        #expect(attempts == 2)
    }

    @Test("Idempotent read repair stops at its configured budget")
    func readRepairExhaustion() async {
        let unavailable = EMCoreError.connectivity(ConnectivityFailure(disposition: .notSent))
        let script = ReadRepairScript([
            .failure(unavailable), .failure(unavailable), .success(42),
        ])

        await #expect(throws: unavailable) {
            try await SupabaseFailureTranslation.read(
                operation: "menu.items",
                policy: AutoRepairPolicy(
                    maximumImmediateAttempts: 1,
                    initialDelay: .zero,
                    maximumDelay: .zero
                ),
                sleep: { _ in },
                jitter: { $0 }
            ) {
                try await script.next()
            }
        }

        let attempts = await script.count()
        #expect(attempts == 2)
    }

    @Test("An unauthenticated read refreshes the session once and verifies by rereading")
    func sessionRepair() async throws {
        let script = ReadRepairScript([.failure(.unauthenticated), .success(42)])
        let probe = SessionRepairProbe()

        let value = try await SupabaseFailureTranslation.read(
            operation: "menu.items",
            policy: AutoRepairPolicy(maximumImmediateAttempts: 0),
            refreshSession: { await probe.repair() }
        ) {
            try await script.next()
        }

        #expect(value == 42)
        #expect(await probe.count() == 1)
        #expect(await script.count() == 2)
    }

    @Test("Session repair cannot loop after its single refresh")
    func sessionRepairLoopPrevention() async {
        let script = ReadRepairScript([
            .failure(.unauthenticated), .failure(.unauthenticated), .success(42),
        ])
        let probe = SessionRepairProbe()

        await #expect(throws: EMCoreError.unauthenticated) {
            try await SupabaseFailureTranslation.read(
                operation: "menu.items",
                policy: AutoRepairPolicy(maximumImmediateAttempts: 0),
                refreshSession: { await probe.repair() }
            ) {
                try await script.next()
            }
        }

        #expect(await probe.count() == 1)
        #expect(await script.count() == 2)
    }
}
