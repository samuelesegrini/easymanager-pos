import Foundation
import EMCore
import EMHardwareKit

public enum OrderSubmissionError: Error, Sendable, Equatable {
    case inProgress
}

public struct OrderSubmissionDependencies: Sendable {
    public let openOrder: @Sendable (UUID, Int, UUID?) async throws -> UUID
    public let addLines: @Sendable (UUID, [NewOrderLine]) async throws -> Void
    public let print: @Sendable (String, PrintJob) async throws -> Void

    public init(
        openOrder: @escaping @Sendable (UUID, Int, UUID?) async throws -> UUID,
        addLines: @escaping @Sendable (UUID, [NewOrderLine]) async throws -> Void,
        print: @escaping @Sendable (String, PrintJob) async throws -> Void
    ) {
        self.openOrder = openOrder
        self.addLines = addLines
        self.print = print
    }

    public static func live(orders: OrderRepository,
                            registry: HardwareRegistry) -> Self {
        Self(
            openOrder: { tableId, covers, waiterId in
                try await orders.openOrder(tableId: tableId, covers: covers,
                                           waiterId: waiterId)
            },
            addLines: { orderId, lines in
                try await orders.addLines(orderId: orderId, lines)
            },
            print: { department, job in
                let printer = try await registry.receiptPrinter(department: department)
                try await printer.print(job)
            }
        )
    }
}

public struct OrderPrintFailure: Sendable, Equatable {
    public let department: String
    public let message: String
}

public struct OrderSubmissionOutcome: Sendable, Equatable {
    public let orderId: UUID
    public let printFailures: [OrderPrintFailure]
}

public struct OrderSubmissionService: Sendable {
    private let dependencies: OrderSubmissionDependencies

    public init(dependencies: OrderSubmissionDependencies) {
        self.dependencies = dependencies
    }

    @MainActor
    public func send(draft: OrderDraft, tableId: UUID, tableName: String,
                     covers: Int, waiterId: UUID?, waiterName: String,
                     time: String) async throws -> OrderSubmissionOutcome {
        let batch = try draft.beginSubmission()
        let orderId: UUID
        do {
            orderId = try await dependencies.openOrder(tableId, covers, waiterId)
            try await dependencies.addLines(orderId, batch.newLines)
        } catch {
            draft.cancelSubmission(batch)
            throw error
        }

        let jobs = OrderPrintBuilder.jobs(tableName: tableName, waiter: waiterName,
                                          time: time, lines: batch.lines)
        draft.completeSubmission(batch)

        var failures: [OrderPrintFailure] = []
        for department in jobs.keys.sorted() {
            guard let job = jobs[department] else { continue }
            do {
                try await dependencies.print(department, job)
            } catch let error as HardwareError {
                failures.append(.init(department: department,
                                      message: error.displayMessage))
            } catch {
                failures.append(.init(department: department,
                                      message: error.localizedDescription))
            }
        }
        return OrderSubmissionOutcome(orderId: orderId, printFailures: failures)
    }
}
