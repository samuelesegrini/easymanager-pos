import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import OrderTaking

actor SubmissionRecorder {
    private var events: [String] = []
    func append(_ event: String) { events.append(event) }
    func snapshot() -> [String] { events }
}

enum SubmissionStubError: Error, Equatable {
    case database
    case printer
}

@MainActor
func submissionDraft() -> OrderDraft {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"), variants: [bufala])
    return draft
}

@MainActor @Test func databaseFailureKeepsDraftAndNeverPrints() async {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            throw SubmissionStubError.database
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { _, _ in await recorder.append("print") }
    ))

    await #expect(throws: SubmissionStubError.database) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot() == ["open"])
}

@MainActor @Test func draftIsClearedOnlyAfterPersistenceAndBeforePrint() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let orderId = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            return orderId
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { department, _ in
            let empty = await MainActor.run { draft.isEmpty }
            await recorder.append("print:\(department):empty=\(empty)")
        }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderId)
    #expect(outcome.printFailures.isEmpty)
    #expect(await recorder.snapshot() == [
        "open", "add", "print:pizzeria:empty=true"
    ])
}

@MainActor @Test func printFailureReturnsSavedOutcome() async throws {
    let draft = submissionDraft()
    let orderId = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in orderId },
        addLines: { _, _ in },
        print: { _, _ in throw SubmissionStubError.printer }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderId)
    #expect(outcome.printFailures.map(\.department) == ["pizzeria"])
    #expect(draft.isEmpty)
}
