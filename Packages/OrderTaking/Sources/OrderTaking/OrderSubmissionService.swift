import Foundation
import EMCore
import EMHardwareKit

public enum OrderSubmissionError: Error, Sendable, Equatable {
    case inProgress
    case emptyAuthoritativeResponse
}

public struct OrderSubmissionDependencies: Sendable {
    public let submit: @Sendable (
        UUID, UUID, Int, UUID?, [NewOrderLine]
    ) async throws -> [OrderLine]
    public let print: @Sendable (String, PrintJob) async throws -> Void

    public init(
        submit: @escaping @Sendable (
            UUID, UUID, Int, UUID?, [NewOrderLine]
        ) async throws -> [OrderLine],
        print: @escaping @Sendable (String, PrintJob) async throws -> Void
    ) {
        self.submit = submit
        self.print = print
    }

    public static func live(orders: OrderRepository,
                            registry: HardwareRegistry) -> Self {
        Self(
            submit: { submissionId, tableId, covers, waiterId, lines in
                try await orders.submitOrder(
                    submissionId: submissionId,
                    tableId: tableId,
                    covers: covers,
                    waiterId: waiterId,
                    lines: lines
                )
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
        let authoritativeLines: [OrderLine]
        let orderId: UUID
        do {
            authoritativeLines = try await dependencies.submit(
                batch.id, tableId, covers, waiterId, batch.newLines
            )
            guard let authoritativeOrderId = authoritativeLines.first?.orderId else {
                throw OrderSubmissionError.emptyAuthoritativeResponse
            }
            orderId = authoritativeOrderId
        } catch {
            draft.cancelSubmission(batch)
            throw error
        }

        let jobs = OrderPrintBuilder.jobs(tableName: tableName, waiter: waiterName,
                                          time: time, lines: authoritativeLines)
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
