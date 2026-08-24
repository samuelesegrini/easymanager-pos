import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMOrderTaking
@testable import EasyManager

private actor LifecycleOutbox: OrderOutbox {
    private var intents: [OrderSubmissionIntent]
    private let readFailure: OrderOutboxFailure?

    init(intents: [OrderSubmissionIntent] = [], readFailure: OrderOutboxFailure? = nil) {
        self.intents = intents
        self.readFailure = readFailure
    }

    func persist(_ intent: OrderSubmissionIntent) async throws(OrderOutboxFailure) {
        intents.append(intent)
    }

    func remove(id: UUID) async throws(OrderOutboxFailure) {
        intents.removeAll { $0.id == id }
    }

    func quarantine(id: UUID, diagnosticCode: String) async throws(OrderOutboxFailure) {
        intents.removeAll { $0.id == id }
    }

    func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad {
        if let readFailure { throw readFailure }
        return OrderOutboxLoad(intents: intents, incidents: [])
    }
}

private actor LifecycleTransport: OrderSubmissionTransport {
    private(set) var submissions = 0

    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        submissions += 1
        return OrderSubmissionReceipt(orderID: UUID(), lines: [])
    }

    func count() -> Int { submissions }
}

private func lifecycleIntent() -> OrderSubmissionIntent {
    OrderSubmissionIntent(
        id: UUID(),
        tableID: UUID(),
        covers: 1,
        waiterID: nil,
        lines: [NewOrderLine(menuItemId: UUID(), quantity: 1)],
        createdAt: Date(timeIntervalSince1970: 1)
    )
}

@MainActor
private func lifecycleModel(delivery: OrderDelivery) throws -> AppModel {
    AppModel(
        session: PreviewStationSession(),
        orderDelivery: delivery,
        data: try AppData.live(configuration: EMCoreConfiguration(
            endpoint: URL(string: "https://example.invalid")!,
            publicKey: "public-key",
            sessionPersistence: .memory
        ))
    )
}

@MainActor @Test func hostLifecycleReplaysOrdersWithoutOpeningSala() async throws {
    let transport = LifecycleTransport()
    let model = try lifecycleModel(delivery: OrderDelivery(
        outbox: LifecycleOutbox(intents: [lifecycleIntent()]),
        transport: transport
    ))

    await model.repairOrderDelivery()

    #expect(model.orderDeliveryState == .ready(pending: 0))
    #expect(await transport.count() == 1)
}

@MainActor @Test func unreadableOutboxRemainsVisibleInsteadOfLookingEmpty() async throws {
    let failure = OrderOutboxFailure(diagnosticCode: "read")
    let model = try lifecycleModel(delivery: OrderDelivery(
        outbox: LifecycleOutbox(readFailure: failure),
        transport: LifecycleTransport()
    ))

    await model.repairOrderDelivery()

    #expect(model.orderDeliveryState == .failed(code: "read"))
}
