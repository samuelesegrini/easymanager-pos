import Foundation
import Testing
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking

actor SubmissionRecorder {
    private var events: [String] = []
    private var submissionIDs: [UUID] = []

    func append(_ event: String) {
        events.append(event)
    }

    func appendSubmission(_ id: UUID, lineCount: Int) {
        submissionIDs.append(id)
        events.append("submit:\(lineCount)")
    }

    func snapshot() -> (events: [String], submissionIDs: [UUID]) {
        (events, submissionIDs)
    }
}

private enum SubmissionGateError: Error, Equatable {
    case timeout
}

actor SubmissionGate {
    private var isOpen = false

    func wait(timeout: Duration = .seconds(2)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !isOpen {
            guard clock.now < deadline else {
                throw SubmissionGateError.timeout
            }
            try await clock.sleep(for: .milliseconds(10))
        }
    }

    func open() {
        isOpen = true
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

@Test func submissionGateTimesOutInsteadOfHanging() async {
    let gate = SubmissionGate()

    await #expect(throws: SubmissionGateError.timeout) {
        try await gate.wait(timeout: .milliseconds(20))
    }
}

@MainActor @Test func concurrentSendOnSameDraftIsRejectedBeforeDependencies() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { submissionID, _, _, _, lines in
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            await enteredPersistence.open()
            try await releasePersistence.wait()
            return [authoritativeLine(
                orderID: orderID, itemName: "Margherita", unitPriceCents: 1_050,
                department: "pizzeria",
                variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)]
            )]
        },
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
    try await enteredPersistence.wait()

    await #expect(throws: OrderSubmissionError.inProgress) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(await recorder.snapshot().events == ["submit:1"])

    await releasePersistence.open()
    _ = try await firstSend.value
    #expect(await recorder.snapshot().events == ["submit:1", "print:pizzeria"])
}

@MainActor @Test func successfulSubmissionPreservesDifferentLineAddedDuringPersistence() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    let coffee = item("Caffè", 120, "bar")
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { submissionID, _, _, _, lines in
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            await enteredPersistence.open()
            try await releasePersistence.wait()
            return [authoritativeLine(
                orderID: orderID, itemName: "Margherita", unitPriceCents: 800,
                department: "pizzeria"
            )]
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
    try await enteredPersistence.wait()
    draft.add(coffee, quantity: 2)
    await releasePersistence.open()
    _ = try await send.value

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.menuItemId == coffee.id)
    #expect(draft.items.first?.quantity == 2)
    #expect(await recorder.snapshot().events == ["submit:1", "print:pizzeria"])
}

@MainActor @Test func successfulSubmissionPreservesOnlyExtraMergedQuantity() async throws {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    draft.add(pizza)
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, lines in
            await recorder.append("submit:\(lines.first?.quantity ?? -1)")
            await enteredPersistence.open()
            try await releasePersistence.wait()
            return [authoritativeLine(
                orderID: orderID, itemName: "Margherita", unitPriceCents: 800,
                department: "pizzeria", quantity: 1
            )]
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
    try await enteredPersistence.wait()
    draft.add(pizza, quantity: 2)
    await releasePersistence.open()
    _ = try await send.value

    #expect(draft.items.count == 1)
    #expect(draft.items.first?.menuItemId == pizza.id)
    #expect(draft.items.first?.quantity == 2)
    #expect(draft.total == Money(cents: 1_600))
    #expect(await recorder.snapshot().events == ["submit:1", "print:1"])
}

@MainActor @Test
func databaseFailurePreservesEditsAndRetriesTheSameSubmissionIdentity() async throws {
    let draft = OrderDraft()
    let pizza = item("Margherita", 800, "pizzeria")
    let coffee = item("Caffè", 120, "bar")
    // Stesso tavolo per tutti e tre gli invii: l'identità della submission in
    // sospeso è per tavolo, un tavolo diverso è un'altra comanda.
    let tableId = UUID()
    draft.add(pizza)
    let enteredPersistence = SubmissionGate()
    let releasePersistence = SubmissionGate()
    let attempts = SubmissionAttemptCounter()
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { submissionID, _, _, _, lines in
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            let attempt = await attempts.next()
            if attempt == 1 {
                await enteredPersistence.open()
                try await releasePersistence.wait()
                throw SubmissionStubError.database
            }
            let input = try #require(lines.first)
            return [authoritativeLine(
                orderID: orderID,
                itemName: input.menuItemId == pizza.id ? "Margherita" : "Caffè",
                unitPriceCents: input.menuItemId == pizza.id ? 800 : 120,
                department: input.menuItemId == pizza.id ? "pizzeria" : "bar",
                quantity: input.quantity
            )]
        },
        print: { _, _ in }
    ))

    let firstSend = Task { @MainActor in
        try await service.send(
            draft: draft, tableId: tableId, tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    try await enteredPersistence.wait()
    draft.add(coffee)
    await releasePersistence.open()

    await #expect(throws: SubmissionStubError.database) {
        try await firstSend.value
    }
    #expect(Set(draft.items.map(\.menuItemId)) == [pizza.id, coffee.id])

    _ = try await service.send(
        draft: draft, tableId: tableId, tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(draft.items.map(\.menuItemId) == [coffee.id])

    _ = try await service.send(
        draft: draft, tableId: tableId, tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(draft.isEmpty)

    let submissionIDs = await recorder.snapshot().submissionIDs
    #expect(submissionIDs.count == 3)
    #expect(submissionIDs[0] == submissionIDs[1])
    #expect(submissionIDs[2] != submissionIDs[1])
}

@MainActor @Test func databaseFailureKeepsDraftAndNeverPrints() async {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { submissionID, _, _, _, lines in
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            throw SubmissionStubError.database
        },
        print: { _, _ in await recorder.append("print") }
    ))

    await #expect(throws: SubmissionStubError.database) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot().events == ["submit:1"])
}

@MainActor @Test func emptyAuthoritativeResponseKeepsDraftAndNeverPrints() async {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [] },
        print: { _, _ in await recorder.append("print") }
    ))

    await #expect(throws: OrderSubmissionError.emptyAuthoritativeResponse) {
        try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
    }
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot().events.isEmpty)
}

@MainActor @Test func printingUsesOnlyAuthoritativeServerSnapshots() async throws {
    let draft = OrderDraft()
    draft.add(
        item("Nome client", 800, "reparto-client", variants: [bufala]),
        variants: [bufala], note: "nota client", course: 1
    )
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            [authoritativeLine(
                orderID: orderID, itemName: "Nome server", unitPriceCents: 1_175,
                department: "reparto-server", quantity: 3,
                variants: [OrderVariant(name: "Variante server", priceDeltaCents: 375)],
                note: "nota server", course: 2
            )]
        },
        print: { department, job in
            await recorder.append("department:\(department)")
            for line in job.lines {
                await recorder.append(
                    "line:\(line.text):\(line.quantity.map(String.init) ?? "nil")"
                )
            }
        }
    ))

    _ = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )

    #expect(await recorder.snapshot().events == [
        "department:reparto-server",
        "line:2ª PORTATA:nil",
        "line:Nome server:3",
        "line:Variante server:nil",
        "line:nota server:nil",
    ])
}

@MainActor @Test func printFailureDoesNotPreventLaterDepartment() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    draft.add(item("Caffè", 120, "bar"))
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in mixedDepartmentLines(orderID: orderID) },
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

    #expect(await recorder.snapshot().events == ["bar", "pizzeria"])
    #expect(outcome.orderId == orderID)
    #expect(outcome.printFailures.map(\.department) == ["bar"])
    #expect(draft.isEmpty)
}

@MainActor @Test func draftIsCompletedAfterPersistenceAndBeforePrint() async throws {
    let draft = submissionDraft()
    let recorder = SubmissionRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { submissionID, _, _, _, lines in
            await recorder.appendSubmission(submissionID, lineCount: lines.count)
            return [authoritativeLine(
                orderID: orderID, itemName: "Margherita", unitPriceCents: 1_050,
                department: "pizzeria",
                variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)]
            )]
        },
        print: { department, _ in
            let empty = await MainActor.run { draft.isEmpty }
            await recorder.append("print:\(department):empty=\(empty)")
        }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderID)
    #expect(outcome.printFailures.isEmpty)
    #expect(await recorder.snapshot().events == [
        "submit:1", "print:pizzeria:empty=true",
    ])
}

@MainActor @Test func printFailureReturnsSavedOutcome() async throws {
    let draft = submissionDraft()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            [authoritativeLine(
                orderID: orderID, itemName: "Margherita", unitPriceCents: 1_050,
                department: "pizzeria"
            )]
        },
        print: { _, _ in throw SubmissionStubError.printer }
    ))

    let outcome = try await service.send(
        draft: draft, tableId: UUID(), tableName: "1", covers: 2,
        waiterId: nil, waiterName: "Mario", time: "20:14"
    )
    #expect(outcome.orderId == orderID)
    #expect(outcome.printFailures.map(\.department) == ["pizzeria"])
    #expect(draft.isEmpty)
}

// `confirmation` è lo strumento di Swift Testing per gli eventi async: invece di
// contare a mano in un attore, dichiara quante volte un callback deve scattare.
@MainActor @Test func printsExactlyOncePerDepartmentOnTheHappyPath() async throws {
    let draft = OrderDraft()
    draft.add(item("Margherita", 800, "pizzeria"))
    draft.add(item("Caffè", 120, "bar"))
    let orderID = UUID()

    try await confirmation("una comanda per reparto", expectedCount: 2) { printed in
        let service = OrderSubmissionService(dependencies: .init(
            submit: { _, _, _, _, _ in mixedDepartmentLines(orderID: orderID) },
            print: { _, _ in printed() }
        ))
        let outcome = try await service.send(
            draft: draft, tableId: UUID(), tableName: "1", covers: 2,
            waiterId: nil, waiterName: "Mario", time: "20:14"
        )
        #expect(outcome.printFailures.isEmpty)
        #expect(draft.isEmpty)
    }
}

@MainActor @Test func reprintReturnsOnlyTheDepartmentsThatFailAgain() async {
    let failures = ["pizzeria", "bar"].map {
        OrderPrintFailure(
            department: $0,
            diagnosticDetail: "paperOut",
            job: OrderPrintTicket(
                department: $0,
                title: "TAVOLO 5",
                lines: [.init(text: "Diavola", quantity: 1)]
            )
        )
    }
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [] },
        print: { department, _ in
            if department == "bar" { throw HardwareIssue.paperOut }  // il bar è ancora senza carta
        }
    ))

    let stillFailing = await service.reprint(failures)

    #expect(stillFailing.map(\.department) == ["bar"])
    #expect(stillFailing.first?.diagnosticCode == "order-print-failed")
    #expect(stillFailing.first?.diagnosticDetail == "paperOut")
}
