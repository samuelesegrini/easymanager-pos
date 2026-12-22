import Foundation
import Testing
@testable import EMOrderTaking

private actor DeliveryTrace {
    private var events: [String] = []
    func append(_ event: String) { events.append(event) }
    func snapshot() -> [String] { events }
}

private actor MemoryOrderOutbox: OrderOutbox {
    private var intents: [OrderSubmissionIntent] = []
    let trace: DeliveryTrace

    init(trace: DeliveryTrace) { self.trace = trace }

    func persist(_ intent: OrderSubmissionIntent) async throws(OrderOutboxFailure) {
        await trace.append("persist:\(intent.id)")
        if !intents.contains(where: { $0.id == intent.id }) { intents.append(intent) }
    }

    func remove(id: UUID) async throws(OrderOutboxFailure) {
        await trace.append("remove:\(id)")
        intents.removeAll { $0.id == id }
    }

    func quarantine(id: UUID, diagnosticCode: String) async throws(OrderOutboxFailure) {
        await trace.append("quarantine:\(id):\(diagnosticCode)")
        intents.removeAll { $0.id == id }
    }

    func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad {
        OrderOutboxLoad(intents: intents, incidents: [])
    }
}

private actor ScriptedOrderTransport: OrderSubmissionTransport {
    private var failures: [OrderTransportFailure]
    private let orderID: UUID
    private let trace: DeliveryTrace

    init(failures: [OrderTransportFailure], orderID: UUID, trace: DeliveryTrace) {
        self.failures = failures
        self.orderID = orderID
        self.trace = trace
    }

    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        await trace.append("send:\(intent.id)")
        if !failures.isEmpty { throw failures.removeFirst() }
        return OrderSubmissionReceipt(orderID: orderID, lines: [])
    }
}

private actor SlowReplayTransport: OrderSubmissionTransport {
    private var attempts = 0
    private(set) var maximumConcurrentCalls = 0
    private var activeCalls = 0

    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        attempts += 1
        activeCalls += 1
        maximumConcurrentCalls = max(maximumConcurrentCalls, activeCalls)
        defer { activeCalls -= 1 }
        if attempts == 1 {
            throw .unavailable(outcomeMayHaveCommitted: false)
        }
        try? await Task.sleep(for: .milliseconds(30))
        return OrderSubmissionReceipt(orderID: UUID(), lines: [])
    }

    func attemptCount() -> Int { attempts }
}

private func deliveryIntent(id: UUID = UUID()) -> OrderSubmissionIntent {
    OrderSubmissionIntent(
        id: id,
        tableID: UUID(),
        covers: 2,
        waiterID: nil,
        lines: [NewOrderLine(menuItemId: UUID(), quantity: 1)],
        createdAt: Date(timeIntervalSince1970: 1)
    )
}

@Test func deliveryPersistsBeforeItDispatches() async throws {
    let trace = DeliveryTrace()
    let outbox = MemoryOrderOutbox(trace: trace)
    let orderID = UUID()
    let transport = ScriptedOrderTransport(failures: [], orderID: orderID, trace: trace)
    let delivery = OrderDelivery(outbox: outbox, transport: transport)
    let intent = deliveryIntent()

    let outcome = try await delivery.deliver(intent)

    #expect(outcome == .delivered(OrderSubmissionReceipt(orderID: orderID, lines: [])))
    #expect(await trace.snapshot() == [
        "persist:\(intent.id)", "send:\(intent.id)", "remove:\(intent.id)",
    ])
}

@Test func uncertainDeliveryStaysQueuedAndReplaysWithTheSameIdentity() async throws {
    let trace = DeliveryTrace()
    let outbox = MemoryOrderOutbox(trace: trace)
    let orderID = UUID()
    let transport = ScriptedOrderTransport(
        failures: [.unavailable(outcomeMayHaveCommitted: true)],
        orderID: orderID,
        trace: trace
    )
    let delivery = OrderDelivery(outbox: outbox, transport: transport)
    let intent = deliveryIntent()

    let first = try await delivery.deliver(intent)
    #expect(first == .queued(id: intent.id, reason: .uncertainOutcome))
    #expect(try await outbox.load().intents.map(\.id) == [intent.id])

    let replay = try await delivery.drain()
    #expect(replay.outcomes == [.delivered(OrderSubmissionReceipt(orderID: orderID, lines: []))])
    #expect(replay.incidents.isEmpty)
    #expect(try await outbox.load().intents.isEmpty)
    #expect(await trace.snapshot().filter { $0 == "send:\(intent.id)" }.count == 2)
}

@Test func definitiveRejectionIsRemovedAndNeverReplayed() async throws {
    let trace = DeliveryTrace()
    let outbox = MemoryOrderOutbox(trace: trace)
    let rejection = OrderRejection(code: "invalid-order")
    let transport = ScriptedOrderTransport(
        failures: [.rejected(rejection)],
        orderID: UUID(),
        trace: trace
    )
    let delivery = OrderDelivery(outbox: outbox, transport: transport)
    let intent = deliveryIntent()

    let outcome = try await delivery.deliver(intent)

    #expect(outcome == .rejected(rejection))
    #expect(try await outbox.load().intents.isEmpty)
    #expect(try await delivery.drain().outcomes.isEmpty)
    #expect(await trace.snapshot().contains("quarantine:\(intent.id):invalid-order"))
}

@Test func fileOutboxSurvivesProcessRestartWithTheSameIntent() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let expected = deliveryIntent()
    let firstProcess = FileOrderOutbox(directory: directory)
    try await firstProcess.persist(expected)

    let restartedProcess = FileOrderOutbox(directory: directory)

    #expect(try await restartedProcess.load().intents == [expected])
}

@Test func corruptOutboxEntriesAreQuarantinedWithoutBlockingValidOrders() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = FileOrderOutbox(directory: directory)
    let expected = deliveryIntent()
    try await outbox.persist(expected)
    let corrupt = directory.appending(path: "corrupt.json")
    try Data("not-json".utf8).write(to: corrupt)

    let load = try await outbox.load()

    #expect(load.intents == [expected])
    #expect(load.incidents == [OrderOutboxIncident(
        entry: "corrupt.json",
        diagnosticCode: "invalid-envelope"
    )])
    #expect(!FileManager.default.fileExists(atPath: corrupt.path()))
    #expect(FileManager.default.fileExists(
        atPath: directory.appending(path: "quarantine/corrupt.json").path()
    ))
}

@Test func concurrentDrainRequestsCoalesceToOneReplay() async throws {
    let trace = DeliveryTrace()
    let outbox = MemoryOrderOutbox(trace: trace)
    let transport = SlowReplayTransport()
    let delivery = OrderDelivery(outbox: outbox, transport: transport)
    _ = try await delivery.deliver(deliveryIntent())

    async let first = delivery.drain()
    await Task.yield()
    async let second = delivery.drain()
    let reports = try await (first, second)

    #expect(await transport.attemptCount() == 2)
    #expect(await transport.maximumConcurrentCalls == 1)
    #expect(reports.0 == reports.1)
    #expect(reports.0.outcomes.count == 1)
    #expect(try await outbox.load().intents.isEmpty)
}

private actor UnreadableOrderOutbox: OrderOutbox {
    func persist(_ intent: OrderSubmissionIntent) async throws(OrderOutboxFailure) {}
    func remove(id: UUID) async throws(OrderOutboxFailure) {}
    func quarantine(id: UUID, diagnosticCode: String) async throws(OrderOutboxFailure) {}
    func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad {
        throw OrderOutboxFailure(diagnosticCode: "read")
    }
}

private actor RemoveFailingOutbox: OrderOutbox {
    private var intent: OrderSubmissionIntent?

    func persist(_ intent: OrderSubmissionIntent) async throws(OrderOutboxFailure) {
        self.intent = intent
    }

    func remove(id: UUID) async throws(OrderOutboxFailure) {
        throw OrderOutboxFailure(diagnosticCode: "remove")
    }

    func quarantine(id: UUID, diagnosticCode: String) async throws(OrderOutboxFailure) {
        intent = nil
    }

    func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad {
        OrderOutboxLoad(intents: intent.map { [$0] } ?? [], incidents: [])
    }
}

@Test func deliveredCleanupFailureIsVisibleAndSafeToReplay() async throws {
    let trace = DeliveryTrace()
    let outbox = RemoveFailingOutbox()
    let orderID = UUID()
    let intent = deliveryIntent()
    let delivery = OrderDelivery(
        outbox: outbox,
        transport: ScriptedOrderTransport(failures: [], orderID: orderID, trace: trace)
    )

    let outcome = try await delivery.deliver(intent)

    guard case .deliveredPendingCleanup(let receipt, let incident) = outcome else {
        Issue.record("Expected a confirmed delivery with visible cleanup failure")
        return
    }
    #expect(receipt.orderID == orderID)
    #expect(incident.entry == intent.id.uuidString)
    #expect(incident.diagnosticCode == "delivered-cleanup")
    #expect(try await delivery.pendingCount() == 1)
}

@Test func drainReportsLocalReadFailure() async {
    let trace = DeliveryTrace()
    let delivery = OrderDelivery(
        outbox: UnreadableOrderOutbox(),
        transport: ScriptedOrderTransport(failures: [], orderID: UUID(), trace: trace)
    )

    await #expect(throws: OrderDeliveryFailure.localDurability(
        OrderOutboxFailure(diagnosticCode: "read")
    )) {
        try await delivery.drain()
    }
}

/// Holds the first dispatch until the test lets it go.
private actor GatedTransport: OrderSubmissionTransport {
    private var gate: CheckedContinuation<Void, Never>?
    private var started: CheckedContinuation<Void, Never>?
    private(set) var attempts = 0

    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        attempts += 1
        await withCheckedContinuation { continuation in
            gate = continuation
            started?.resume()
            started = nil
        }
        return OrderSubmissionReceipt(orderID: UUID(), lines: [])
    }

    func waitUntilSending() async {
        guard gate == nil else { return }
        await withCheckedContinuation { started = $0 }
    }

    func release() {
        gate?.resume()
        gate = nil
    }
}

@Test func aReplayLeavesAloneTheOrderBeingSent() async throws {
    let outbox = MemoryOrderOutbox(trace: DeliveryTrace())
    let transport = GatedTransport()
    let delivery = OrderDelivery(outbox: outbox, transport: transport)
    let intent = deliveryIntent()

    async let sent = delivery.deliver(intent)
    await transport.waitUntilSending()
    let replay = try await delivery.drain()
    await transport.release()
    _ = try await sent

    #expect(replay.outcomes.isEmpty)
    #expect(await transport.attempts == 1)
    #expect(try await delivery.pendingCount() == 0)
}
