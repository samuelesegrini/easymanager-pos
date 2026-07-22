import Foundation
import Testing
import EMCore
import EMHardwareKit
import OrderTaking
@testable import EasyManager

private enum SalaFlowStubError: LocalizedError {
    case database
    case printer

    var errorDescription: String? {
        switch self {
        case .database: "database unavailable"
        case .printer: "printer offline"
        }
    }
}

private actor SalaFlowRecorder {
    private(set) var events: [String] = []
    private(set) var jobs: [PrintJob] = []

    func append(_ event: String, job: PrintJob? = nil) {
        events.append(event)
        if let job { jobs.append(job) }
    }

    func snapshot() -> (events: [String], jobs: [PrintJob]) {
        (events, jobs)
    }
}

private actor SalaFlowGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }
}

@MainActor
private func makeStaff() -> Staff {
    let data = Data(#"""
    {
        "id":"00000000-0000-0000-0000-000000000111",
        "name":"Giulia",
        "permissions":["sala"],
        "active":true
    }
    """#.utf8)
    return try! JSONDecoder().decode(Staff.self, from: data)
}

@MainActor
private func makeTable() -> TableStatus {
    TableStatus(
        tableId: UUID(uuidString: "00000000-0000-0000-0000-000000000222")!,
        roomId: UUID(), name: "1", seats: 4, posX: 0, posY: 0,
        shape: "square", orderId: nil, covers: 2, openedAt: nil, occupied: false
    )
}

@MainActor
private func makeDraft() -> OrderDraft {
    let item = MenuItem(
        id: UUID(), categoryId: UUID(), name: "Margherita", priceCents: 800,
        vatRate: 10, department: "pizzeria", variants: [], allergens: [],
        soldOut: false, sort: 0
    )
    let draft = OrderDraft()
    draft.add(item)
    return draft
}

@MainActor
private func makeModel(
    service: OrderSubmissionService,
    now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 55_384) }
) -> SalaFlowModel {
    SalaFlowModel(
        staff: makeStaff(),
        dependencies: .init(
            loadMenu: { ([], []) },
            loadDevices: { [] },
            makeSubmissionService: { _ in service },
            now: now,
            timeZone: { TimeZone(secondsFromGMT: 0)! }
        )
    )
}

@MainActor @Test
func successfulSendReturnsTrueShowsMessageAndUsesFlowContext() async throws {
    let recorder = SalaFlowRecorder()
    let expectedOrderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { tableID, covers, waiterID in
            await recorder.append("open:\(tableID):\(covers):\(waiterID?.uuidString ?? "nil")")
            return expectedOrderID
        },
        addLines: { orderID, lines in
            await recorder.append("add:\(orderID):\(lines.count)")
        },
        print: { department, job in
            await recorder.append("print:\(department)", job: job)
        }
    ))
    let draft = makeDraft()
    let table = makeTable()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: table)

    #expect(saved)
    #expect(model.lastMessage == "Comanda inviata.")
    #expect(model.lastError == nil)
    #expect(!model.sending)
    #expect(draft.isEmpty)
    let snapshot = await recorder.snapshot()
    #expect(snapshot.events == [
        "open:\(table.tableId):2:\(makeStaff().id)",
        "add:\(expectedOrderID):1",
        "print:pizzeria",
    ])
    #expect(snapshot.jobs.first?.title == "TAVOLO 1")
    #expect(snapshot.jobs.first?.subtitle == "Giulia · 15:23")
}

@MainActor @Test
func printFailureReturnsTrueAndShowsSavedButNotPrintedError() async {
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() },
        addLines: { _, _ in },
        print: { _, _ in throw SalaFlowStubError.printer }
    ))
    let draft = makeDraft()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: makeTable())

    #expect(saved)
    #expect(model.lastMessage == nil)
    #expect(model.lastError == "Comanda salvata, ma stampa fallita — pizzeria: printer offline")
    #expect(draft.isEmpty)
}

@MainActor @Test
func databaseFailureReturnsFalseAndPreservesDraftForCurrentNavigation() async {
    let recorder = SalaFlowRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            throw SalaFlowStubError.database
        },
        addLines: { _, _ in await recorder.append("add") },
        print: { _, _ in await recorder.append("print") }
    ))
    let draft = makeDraft()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: makeTable())

    #expect(!saved)
    #expect(model.lastMessage == nil)
    #expect(model.lastError == "Comanda NON inviata: database unavailable")
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot().events == ["open"])
}

@MainActor @Test
func sendingGuardRejectsASecondSendWithoutStartingAnotherSubmission() async throws {
    let entered = SalaFlowGate()
    let release = SalaFlowGate()
    let recorder = SalaFlowRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            await entered.open()
            await release.wait()
            return UUID()
        },
        addLines: { _, _ in },
        print: { _, _ in }
    ))
    let model = makeModel(service: service)
    let firstDraft = makeDraft()
    let secondDraft = makeDraft()

    let first = Task { @MainActor in
        await model.send(draft: firstDraft, table: makeTable())
    }
    await entered.wait()
    #expect(model.sending)

    let secondSaved = await model.send(draft: secondDraft, table: makeTable())

    #expect(!secondSaved)
    #expect(!secondDraft.isEmpty)
    #expect(await recorder.snapshot().events == ["open"])
    await release.open()
    #expect(await first.value)
    #expect(!model.sending)
}

@MainActor @Test
func emptyDraftIsRejectedBeforeSubmissionStarts() async {
    let recorder = SalaFlowRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in
            await recorder.append("open")
            return UUID()
        },
        addLines: { _, _ in },
        print: { _, _ in }
    ))
    let model = makeModel(service: service)

    let saved = await model.send(draft: OrderDraft(), table: makeTable())

    #expect(!saved)
    #expect(await recorder.snapshot().events.isEmpty)
}

@MainActor @Test
func loadPublishesMenuAndDeviceData() async throws {
    let category = MenuCategory(id: UUID(), name: "Pizze", sort: 1)
    let item = MenuItem(
        id: UUID(), categoryId: category.id, name: "Margherita", priceCents: 800,
        vatRate: 10, department: "pizzeria", variants: [], allergens: [],
        soldOut: false, sort: 1
    )
    let deviceData = Data(#"""
    [{
        "id":"00000000-0000-0000-0000-000000000333",
        "name":"Pizzeria","kind":"receipt_printer","driver":"epson_epos",
        "host":"127.0.0.1","department":"pizzeria","active":true
    }]
    """#.utf8)
    let devices = try JSONDecoder().decode([DeviceRow].self, from: deviceData)
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() }, addLines: { _, _ in }, print: { _, _ in }
    ))
    let model = SalaFlowModel(
        staff: makeStaff(),
        dependencies: .init(
            loadMenu: { ([category], [item]) },
            loadDevices: { devices },
            makeSubmissionService: { _ in service },
            now: Date.init,
            timeZone: { .current }
        )
    )

    await model.load()

    #expect(model.categories == [category])
    #expect(model.items == [item])
    #expect(model.devices == devices)
    #expect(model.lastError == nil)
}

@MainActor @Test
func loadFailureShowsExplicitError() async {
    let service = OrderSubmissionService(dependencies: .init(
        openOrder: { _, _, _ in UUID() }, addLines: { _, _ in }, print: { _, _ in }
    ))
    let model = SalaFlowModel(
        staff: makeStaff(),
        dependencies: .init(
            loadMenu: { throw SalaFlowStubError.database },
            loadDevices: { [] },
            makeSubmissionService: { _ in service },
            now: Date.init,
            timeZone: { .current }
        )
    )

    await model.load()

    #expect(model.lastError == "Dati sala non caricati: database unavailable")
}

@Test
func hhmmFormattingIsDeterministicForAnExplicitTimeZone() {
    let date = Date(timeIntervalSince1970: 55_384)
    let utc = TimeZone(secondsFromGMT: 0)!

    #expect(SalaFlowModel.hhmm(date, timeZone: utc) == "15:23")
}
