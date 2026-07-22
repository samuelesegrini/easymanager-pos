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

actor SubmissionGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.resume()
        }
    }
}

actor SubmissionAttemptCounter {
    private var count = 0

    func next() -> Int {
        count += 1
        return count
    }

    func snapshot() -> Int {
        count
    }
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

@MainActor @Test func concurrentSendOnSameDraftIsRejectedBeforeDependencies() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            await enteredPersistence.open()
            await releasePersistence.wait()
            return UUID()
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { department, _ in
            await recorder.append("print:\(department)")
        }
    ))

    let firstSend = Task { @MainActor in
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    await enteredPersistence.wait()

    await #expect(throws: OrderSubmissionError.inProgress) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(await recorder.snapshot() == ["open"])

    await releasePersistence.open()
    _ = try await firstSend.value
    #expect(await recorder.snapshot() == ["open", "add", "print:pizzeria"])
}

@MainActor @Test func successfulSubmissionPreservesDifferentLineAddedDuringPersistence() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    let coffee = item("Caffè", 120, "bar")
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() },
        addLines: { _, lines in
            await recorder.append("add:\(lines.count)")
            await enteredPersistence.open()
            await releasePersistence.wait()
        },
        print: { department, _ in
            await recorder.append("print:\(department)")
        }
    ))

    let send = Task { @MainActor in
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    await enteredPersistence.wait()
    draft.add(coffee, quantity: 2)
    await releasePersistence.open()
    _ = try await send.value

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.menuItemId == coffee.id)
    #expect(draft.items.first?.quantity == 2)
    #expect(await recorder.snapshot() == ["add:1", "print:pizzeria"])
}

@MainActor @Test func successfulSubmissionPreservesOnlyExtraMergedQuantity() async throws {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza)
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() },
        addLines: { _, lines in
            await recorder.append("add:\(lines.first?.quantity ?? -1)")
            await enteredPersistence.open()
            await releasePersistence.wait()
        },
        print: { _, job in
            let quantity = job.lines.first { $0.text == "Margherita" }?.quantity
            await recorder.append("print:\(quantity ?? -1)")
        }
    ))

    let send = Task { @MainActor in
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    await enteredPersistence.wait()
    draft.add(pizza, quantity: 2)
    await releasePersistence.open()
    _ = try await send.value

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.menuItemId == pizza.id)
    #expect(draft.items.first?.quantity == 2)
    #expect(draft.total == Money(cents: 1_600))
    #expect(await recorder.snapshot() == ["add:1", "print:1"])
}

@MainActor @Test func databaseFailurePreservesInterveningEditsAndAllowsRetry() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    let coffee = item("Caffè", 120, "bar")
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let attempts = SubmissionAttemptCounter()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            let attempt = await attempts.next()
            if attempt == 1 {
                await enteredPersistence.open()
                await releasePersistence.wait()
                throw SubmissionStubError.database
            }
            return UUID()
        },
        addLines: { _, _ in },
        print: { _, _ in }
    ))

    let firstSend = Task { @MainActor in
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    await enteredPersistence.wait()
    draft.add(coffee)
    await releasePersistence.open()

    await #expect(throws: SubmissionStubError.database) {
        try await firstSend.value
    }
    #expect(Set(draft.items.map(\.menuItemId)).count == 2)

    _ = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(draft.isEmpty)
    #expect(await attempts.snapshot() == 2)
}

@MainActor @Test func addLinesFailureKeepsDraftSkipsPrintAndAllowsRetry() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let attempts = SubmissionAttemptCounter()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            return UUID()
        },
        addLines: { _, _ in
            let attempt = await attempts.next()
            await recorder.append("add:\(attempt)")
            if attempt == 1 {
                throw SubmissionStubError.database
            }
        },
        print: { department, _ in
            await recorder.append("print:\(department)")
        }
    ))

    await #expect(throws: SubmissionStubError.database) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot() == ["open", "add:1"])

    _ = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(draft.isEmpty)
    #expect(await recorder.snapshot() == [
        "open", "add:1", "open", "add:2", "print:pizzeria"
    ])
}

@MainActor @Test func printFailureDoesNotPreventLaterDepartment() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    draft.add(item("Caffè", 120, "bar"))
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() },
        addLines: { _, _ in },
        print: { department, _ in
            await recorder.append(department)
            if department == "bar" {
                throw SubmissionStubError.printer
            }
        }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )

    #expect(await recorder.snapshot() == ["bar", "pizzeria"])
    #expect(outcome.printFailures.map(\.department) == ["bar"])
    #expect(draft.isEmpty)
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
