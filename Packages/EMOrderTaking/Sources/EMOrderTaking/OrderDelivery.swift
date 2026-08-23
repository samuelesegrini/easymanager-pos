public import Foundation
public import EMCoreDomain
public import EMDesignSystem

/// The durable, idempotent intent stored before any remote dispatch.
public struct OrderSubmissionIntent: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let tableID: UUID
    public let covers: Int
    public let waiterID: UUID?
    public let lines: [NewOrderLine]
    public let createdAt: Date

    public init(
        id: UUID,
        tableID: UUID,
        covers: Int,
        waiterID: UUID?,
        lines: [NewOrderLine],
        createdAt: Date
    ) {
        self.id = id
        self.tableID = tableID
        self.covers = covers
        self.waiterID = waiterID
        self.lines = lines
        self.createdAt = createdAt
    }
}

/// Authoritative server confirmation for an idempotent submission.
public struct OrderSubmissionReceipt: Sendable, Equatable {
    public let orderID: UUID
    public let lines: [OrderLine]

    public init(orderID: UUID, lines: [OrderLine]) {
        self.orderID = orderID
        self.lines = lines
    }
}

public enum QueueReason: Sendable, Equatable {
    case unavailable
    case uncertainOutcome
}

public struct OrderRejection: Sendable, Equatable {
    public let code: String

    public init(code: String) { self.code = code }
}

/// Delivery is successful when the intent is either confirmed or durably queued.
public enum DeliveryOutcome: Sendable, Equatable {
    case delivered(OrderSubmissionReceipt)
    /// The server confirmed the order, but its idempotent local envelope could
    /// not yet be removed and remains safe to replay.
    case deliveredPendingCleanup(OrderSubmissionReceipt, OrderOutboxIncident)
    case queued(id: UUID, reason: QueueReason)
    case rejected(OrderRejection)
}

/// Failure vocabulary implemented by alternate live transports.
public enum OrderTransportFailure: FallimentoLeggibile, Sendable, Equatable {
    case unavailable(outcomeMayHaveCommitted: Bool)
    case rejected(OrderRejection)

    public var displayMessage: String {
        switch self {
        case .unavailable(let mayHaveCommitted):
            mayHaveCommitted
                ? EsitoDiPersistenza.esitoIncerto.displayMessage
                : EsitoDiPersistenza.serverNonRaggiungibile.displayMessage
        case .rejected(let rejection):
            EsitoDiPersistenza.rifiutata(rejection.code).displayMessage
        }
    }
}

public protocol OrderSubmissionTransport: Sendable {
    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt
}

public struct OrderOutboxFailure: Error, Sendable, Equatable {
    public let diagnosticCode: String

    public init(diagnosticCode: String) { self.diagnosticCode = diagnosticCode }
}

/// A local envelope that could not be decoded and was moved out of replay.
public struct OrderOutboxIncident: Sendable, Equatable {
    public let entry: String
    public let diagnosticCode: String

    public init(entry: String, diagnosticCode: String) {
        self.entry = entry
        self.diagnosticCode = diagnosticCode
    }
}

/// One atomic read of durable intents and any corruption discovered during it.
public struct OrderOutboxLoad: Sendable, Equatable {
    public let intents: [OrderSubmissionIntent]
    public let incidents: [OrderOutboxIncident]

    public init(intents: [OrderSubmissionIntent], incidents: [OrderOutboxIncident]) {
        self.intents = intents
        self.incidents = incidents
    }
}

/// Atomic local persistence for order intents.
public protocol OrderOutbox: Sendable {
    func persist(_ intent: OrderSubmissionIntent) async throws(OrderOutboxFailure)
    func remove(id: UUID) async throws(OrderOutboxFailure)
    func quarantine(id: UUID, diagnosticCode: String) async throws(OrderOutboxFailure)
    func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad
}

public enum OrderDeliveryFailure: FallimentoLeggibile, Sendable, Equatable {
    case invalidInput(code: String)
    case localDurability(OrderOutboxFailure)

    public var displayMessage: String {
        switch self {
        case .invalidInput(let code):
            EsitoDiPersistenza.rifiutata(code).displayMessage
        case .localDurability:
            String(localized: "Comanda non messa in coda sul dispositivo.", bundle: .module)
        }
    }
}

/// Results from one bounded FIFO replay pass.
public struct OrderDrainReport: Sendable, Equatable {
    public let outcomes: [DeliveryOutcome]
    public let incidents: [OrderOutboxIncident]

    public init(outcomes: [DeliveryOutcome], incidents: [OrderOutboxIncident]) {
        self.outcomes = outcomes
        self.incidents = incidents
    }
}

public protocol OrderDelivering: Sendable {
    func deliver(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderDeliveryFailure) -> DeliveryOutcome
}

/// Owns persistence-before-send and FIFO replay for order submissions.
public actor OrderDelivery: OrderDelivering {
    private let outbox: any OrderOutbox
    private let transport: any OrderSubmissionTransport
    private var drainTask: Task<Result<OrderDrainReport, OrderDeliveryFailure>, Never>?

    public init(
        outbox: any OrderOutbox,
        transport: any OrderSubmissionTransport
    ) {
        self.outbox = outbox
        self.transport = transport
    }

    public func deliver(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderDeliveryFailure) -> DeliveryOutcome {
        guard intent.covers > 0 else { throw .invalidInput(code: "covers") }
        guard !intent.lines.isEmpty, intent.lines.allSatisfy({ $0.quantity > 0 }) else {
            throw .invalidInput(code: "lines")
        }
        do {
            try await outbox.persist(intent)
        } catch {
            throw .localDurability(error)
        }
        return try await dispatch(intent)
    }

    /// Replays pending intents once, in FIFO order. Concurrent drains coalesce.
    public func drain() async throws(OrderDeliveryFailure) -> OrderDrainReport {
        if let drainTask {
            return try await value(from: drainTask)
        }

        let task = Task { () -> Result<OrderDrainReport, OrderDeliveryFailure> in
            do {
                return .success(try await self.performDrain())
            } catch let failure as OrderDeliveryFailure {
                return .failure(failure)
            } catch {
                return .failure(.localDurability(OrderOutboxFailure(
                    diagnosticCode: "unexpected-drain"
                )))
            }
        }
        drainTask = task
        let result = await task.value
        drainTask = nil
        switch result {
        case .success(let report):
            return report
        case .failure(let failure):
            throw failure
        }
    }

    private func value(
        from task: Task<Result<OrderDrainReport, OrderDeliveryFailure>, Never>
    ) async throws(OrderDeliveryFailure) -> OrderDrainReport {
        switch await task.value {
        case .success(let report):
            return report
        case .failure(let failure):
            throw failure
        }
    }

    private func performDrain() async throws(OrderDeliveryFailure) -> OrderDrainReport {
        let load: OrderOutboxLoad
        do {
            load = try await outbox.load()
        } catch {
            throw .localDurability(error)
        }

        var outcomes: [DeliveryOutcome] = []
        var incidents = load.incidents
        for intent in load.intents {
            guard !Task.isCancelled else { break }
            let outcome = try await dispatch(intent)
            outcomes.append(outcome)
            if case .deliveredPendingCleanup(_, let incident) = outcome {
                incidents.append(incident)
            }
            if case .queued = outcome { break }
        }
        return OrderDrainReport(outcomes: outcomes, incidents: incidents)
    }

    /// Number of intents durably waiting for authoritative confirmation.
    public func pendingCount() async throws(OrderOutboxFailure) -> Int {
        try await outbox.load().intents.count
    }

    private func dispatch(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderDeliveryFailure) -> DeliveryOutcome {
        do {
            let receipt = try await transport.submit(intent)
            do {
                try await outbox.remove(id: intent.id)
            } catch {
                return .deliveredPendingCleanup(
                    receipt,
                    OrderOutboxIncident(
                        entry: intent.id.uuidString,
                        diagnosticCode: "delivered-cleanup"
                    )
                )
            }
            return .delivered(receipt)
        } catch {
            let failure = error
            switch failure {
            case .rejected(let rejection):
                do {
                    try await outbox.quarantine(
                        id: intent.id,
                        diagnosticCode: rejection.code
                    )
                } catch {
                    throw .localDurability(error)
                }
                return .rejected(rejection)
            case .unavailable(let outcomeMayHaveCommitted):
                return .queued(
                    id: intent.id,
                    reason: outcomeMayHaveCommitted ? .uncertainOutcome : .unavailable
                )
            }
        }
    }
}

/// One-file-per-intent outbox. Corrupt entries are moved to `quarantine`.
public actor FileOrderOutbox: OrderOutbox {
    private let directory: URL
    private let quarantineDirectory: URL
    private let fileManager: FileManager
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(directory: URL, fileManager: FileManager = .default) {
        self.directory = directory
        quarantineDirectory = directory.appending(path: "quarantine", directoryHint: .isDirectory)
        self.fileManager = fileManager
    }

    public func persist(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderOutboxFailure) {
        do {
            try prepareDirectories()
            let data = try encoder.encode(intent)
            try data.write(to: fileURL(id: intent.id), options: .atomic)
        } catch {
            throw OrderOutboxFailure(diagnosticCode: "persist")
        }
    }

    public func remove(id: UUID) async throws(OrderOutboxFailure) {
        do {
            let url = fileURL(id: id)
            if fileManager.fileExists(atPath: url.path()) {
                try fileManager.removeItem(at: url)
            }
        } catch {
            throw OrderOutboxFailure(diagnosticCode: "remove")
        }
    }

    public func quarantine(
        id: UUID,
        diagnosticCode: String
    ) async throws(OrderOutboxFailure) {
        do {
            try prepareDirectories()
            let source = fileURL(id: id)
            guard fileManager.fileExists(atPath: source.path()) else { return }
            let destination = quarantineDirectory.appending(path: source.lastPathComponent)
            if fileManager.fileExists(atPath: destination.path()) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: source, to: destination)
        } catch {
            throw OrderOutboxFailure(diagnosticCode: "quarantine-\(diagnosticCode)")
        }
    }

    public func load() async throws(OrderOutboxFailure) -> OrderOutboxLoad {
        do {
            try prepareDirectories()
            let urls = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "json" }
            var intents: [OrderSubmissionIntent] = []
            var incidents: [OrderOutboxIncident] = []
            for url in urls {
                do {
                    intents.append(try decoder.decode(
                        OrderSubmissionIntent.self,
                        from: Data(contentsOf: url)
                    ))
                } catch {
                    let destination = quarantineDirectory.appending(path: url.lastPathComponent)
                    if fileManager.fileExists(atPath: destination.path()) {
                        try fileManager.removeItem(at: destination)
                    }
                    try fileManager.moveItem(at: url, to: destination)
                    incidents.append(OrderOutboxIncident(
                        entry: url.lastPathComponent,
                        diagnosticCode: "invalid-envelope"
                    ))
                }
            }
            let sorted = intents.sorted {
                $0.createdAt == $1.createdAt
                    ? $0.id.uuidString < $1.id.uuidString
                    : $0.createdAt < $1.createdAt
            }
            return OrderOutboxLoad(intents: sorted, incidents: incidents)
        } catch {
            throw OrderOutboxFailure(diagnosticCode: "read")
        }
    }

    private func prepareDirectories() throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: quarantineDirectory, withIntermediateDirectories: true)
    }

    private func fileURL(id: UUID) -> URL {
        directory.appending(path: id.uuidString).appendingPathExtension("json")
    }
}

/// EMCore adapter for the feature-owned submission transport.
///
/// Written out rather than conformed retroactively: `Orders` belongs to EMCore,
/// and a conformance declared here would make an EMCore type mean something in
/// a package it has never heard of.
public struct EMCoreOrderTransport: OrderSubmissionTransport {
    private let orders: Orders

    public init(orders: Orders) {
        self.orders = orders
    }

    public func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        let lines: [OrderLine]
        do {
            lines = try await orders.submitOrder(
                submissionId: intent.id,
                tableId: intent.tableID,
                covers: intent.covers,
                waiterId: intent.waiterID,
                lines: intent.lines
            )
        } catch {
            let failure = error
            switch failure {
            case .forbidden:
                throw .rejected(OrderRejection(code: "forbidden"))
            case .validation(let detail):
                throw .rejected(OrderRejection(code: detail.diagnosticCode))
            case .notFound:
                throw .rejected(OrderRejection(code: "not-found"))
            case .conflict(let detail):
                throw .rejected(OrderRejection(code: detail.diagnosticCode))
            case .connectivity(let detail):
                throw .unavailable(outcomeMayHaveCommitted: detail.disposition == .mayHaveCommitted)
            case .cancelled(let disposition):
                throw .unavailable(outcomeMayHaveCommitted: disposition == .mayHaveCommitted)
            case .configuration, .unauthenticated, .invalidResponse, .backend:
                throw .unavailable(outcomeMayHaveCommitted: false)
            }
        }
        guard let orderID = lines.first?.orderId else {
            throw .rejected(OrderRejection(code: "empty-response"))
        }
        return OrderSubmissionReceipt(orderID: orderID, lines: lines)
    }
}
