import Foundation
import Testing
// Dal vocabolario di EMCore servono tre tipi soli: il resto (menù, righe,
// canali) è quello della presa comande, che porta gli stessi nomi.
import struct EMCoreDomain.DeviceConfiguration
import struct EMCoreDomain.Staff
import struct EMCoreDomain.TableStatus
import EMHardwareKit
import EMMoney
@testable import EMOrderTaking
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
    private(set) var jobs: [OrderPrintTicket] = []

    func append(_ event: String, job: OrderPrintTicket? = nil) {
        events.append(event)
        if let job { jobs.append(job) }
    }

    func snapshot() -> (events: [String], jobs: [OrderPrintTicket]) {
        (events, jobs)
    }
}

private actor SalaFlowGate {
    private var isOpen = false

    func wait(timeout: Duration = .seconds(2)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !isOpen {
            guard clock.now < deadline else {
                throw SalaFlowGateError.timeout
            }
            try await clock.sleep(for: .milliseconds(10))
        }
    }

    func open() {
        isOpen = true
    }
}

private enum SalaFlowGateError: Error, Equatable {
    case timeout
}

private actor SalaFlowLoadSequence: OrderCatalogData {
    private var attempts = 0
    let catalog: OrderCatalogSnapshot

    init(catalog: OrderCatalogSnapshot) {
        self.catalog = catalog
    }

    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        attempts += 1
        if attempts == 1 {
            throw .unavailable
        }
        return catalog
    }

    func priceOverrides(
        listID: UUID
    ) async throws(OrderTakingDataFailure) -> [UUID: Int] { [:] }
}

private struct SalaCatalogStub: OrderCatalogData {
    let load: @Sendable () async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot
    let overrides: @Sendable (UUID) async throws(OrderTakingDataFailure) -> [UUID: Int]

    init(
        load: @escaping @Sendable () async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot,
        overrides: @escaping @Sendable (UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] = { _ in [:] }
    ) {
        self.load = load
        self.overrides = overrides
    }

    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        try await load()
    }

    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        try await overrides(listID)
    }
}

private struct FailingSalaCatalog: OrderCatalogData {
    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        throw .unavailable
    }

    func priceOverrides(
        listID: UUID
    ) async throws(OrderTakingDataFailure) -> [UUID: Int] { [:] }
}

private struct SalaSessionStub: OrderSessionData {
    func orderPriceList(orderID: UUID) async throws(OrderTakingDataFailure) -> UUID? { nil }
    func openOrder(
        tableID: UUID,
        covers: Int,
        waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID { UUID() }
    func setOrderPriceList(
        orderID: UUID,
        priceListID: UUID?,
        staffID: UUID?
    ) async throws(OrderTakingDataFailure) {}
    func resolvePriceList(
        channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? { nil }
}

private struct SalaSubmissionStub: SalaFlowModel.SubmissionBuilding {
    let service: OrderSubmissionService

    func makeService() async -> OrderSubmissionService { service }
}

private func emptyCatalog(
    categories: [MenuCategory] = [],
    items: [MenuItem] = []
) -> OrderCatalogSnapshot {
    OrderCatalogSnapshot(
        categories: categories,
        menuItems: items,
        departments: [],
        priceLists: [],
        comboGroups: [],
        comboOptions: []
    )
}

private func salaDependencies(
    service: OrderSubmissionService,
    catalog: any OrderCatalogData = SalaCatalogStub(load: { emptyCatalog() }),
    now: @escaping @Sendable () -> Date = Date.init,
    timeZone: @escaping @Sendable () -> TimeZone = { .current }
) -> SalaFlowModel.Dependencies {
    .init(
        catalog: catalog,
        session: SalaSessionStub(),
        submission: SalaSubmissionStub(service: service),
        now: now,
        timeZone: timeZone
    )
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
private func makeTable() -> TavoloServito {
    TavoloServito(TableStatus(
        tableId: UUID(uuidString: "00000000-0000-0000-0000-000000000222")!,
        roomId: UUID(), name: "1", seats: 4, posX: 0, posY: 0,
        shape: "square", orderId: nil, covers: 2, openedAt: nil, occupied: false
    ))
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

private func makeAuthoritativeLine(
    orderID: UUID = UUID(), itemName: String = "Margherita",
    department: String = "pizzeria", quantity: Int = 1
) -> OrderLine {
    OrderLine(
        id: UUID(), orderId: orderID, menuItemId: UUID(), itemName: itemName,
        unitPriceCents: 800, department: department, vatRate: 10, quantity: quantity,
        variants: [], note: nil, course: 1, status: .inviata,
        createdAt: Date(timeIntervalSince1970: 1_000)
    )
}

@MainActor
private func makeModel(
    service: OrderSubmissionService,
    now: @escaping @Sendable () -> Date = { Date(timeIntervalSince1970: 55_384) }
) -> SalaFlowModel {
    SalaFlowModel(
        staff: makeStaff(),
        dependencies: salaDependencies(
            service: service,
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
        submit: { _, tableID, covers, waiterID, lines in
            await recorder.append(
                "submit:\(tableID):\(covers):\(waiterID?.uuidString ?? "nil"):\(lines.count)"
            )
            return [makeAuthoritativeLine(orderID: expectedOrderID)]
        },
        print: { department, job in
            await recorder.append("print:\(department)", job: job)
        }
    ))
    let draft = makeDraft()
    let table = makeTable()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: table, covers: 2)

    #expect(saved)
    #expect(model.lastMessage == "Comanda inviata.")
    #expect(model.lastError == nil)
    #expect(!model.sending)
    #expect(draft.isEmpty)
    let snapshot = await recorder.snapshot()
    #expect(snapshot.events == [
        "submit:\(table.tableId):2:\(makeStaff().id):1",
        "print:pizzeria",
    ])
    #expect(snapshot.jobs.first?.title == "TAVOLO 1")
    #expect(snapshot.jobs.first?.subtitle == "Giulia · 15:23")
}

@MainActor @Test
func printFailureReturnsTrueAndShowsSavedButNotPrintedError() async {
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [makeAuthoritativeLine(orderID: orderID)] },
        print: { _, _ in throw SalaFlowStubError.printer }
    ))
    let draft = makeDraft()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: makeTable(), covers: 2)

    #expect(saved)
    #expect(model.lastMessage == nil)
    #expect(model.lastError == "Comanda salvata, ma stampa fallita — pizzeria")
    #expect(draft.isEmpty)
}

@MainActor @Test
func databaseFailureReturnsFalseAndPreservesDraftForCurrentNavigation() async {
    let recorder = SalaFlowRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            await recorder.append("submit")
            throw SalaFlowStubError.database
        },
        print: { _, _ in await recorder.append("print") }
    ))
    let draft = makeDraft()
    let model = makeModel(service: service)

    let saved = await model.send(draft: draft, table: makeTable(), covers: 2)

    #expect(!saved)
    #expect(model.lastMessage == nil)
    // Una submit fallita non prova che il server non abbia salvato: il
    // messaggio non deve spingere la sala a riscrivere e a mandare due volte.
    let error = try! #require(model.lastError)
    // La frase è per il cameriere: il codice diagnostico resta nel diario.
    #expect(error.hasPrefix("Esito incerto: "))
    #expect(!error.contains("unavailable"))
    #expect(error.contains("non crea doppioni"))
    #expect(!error.contains("NON inviata"))
    #expect(!draft.isEmpty)
    #expect(await recorder.snapshot().events == ["submit"])
}

@MainActor @Test
func sendingGuardRejectsASecondSendWithoutStartingAnotherSubmission() async throws {
    let entered = SalaFlowGate()
    let release = SalaFlowGate()
    let recorder = SalaFlowRecorder()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            await recorder.append("submit")
            await entered.open()
            try await release.wait()
            return [makeAuthoritativeLine(orderID: orderID)]
        },
        print: { _, _ in }
    ))
    let model = makeModel(service: service)
    let firstDraft = makeDraft()
    let secondDraft = makeDraft()

    let first = Task { @MainActor in
        await model.send(draft: firstDraft, table: makeTable(), covers: 2)
    }
    try await entered.wait()
    #expect(model.sending)

    let secondSaved = await model.send(draft: secondDraft, table: makeTable(), covers: 2)

    #expect(!secondSaved)
    #expect(!secondDraft.isEmpty)
    #expect(await recorder.snapshot().events == ["submit"])
    await release.open()
    #expect(await first.value)
    #expect(!model.sending)
}

@MainActor @Test
func emptyDraftIsRejectedBeforeSubmissionStarts() async {
    let recorder = SalaFlowRecorder()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            await recorder.append("submit")
            return [makeAuthoritativeLine()]
        },
        print: { _, _ in }
    ))
    let model = makeModel(service: service)

    let saved = await model.send(draft: OrderDraft(), table: makeTable(), covers: 2)

    #expect(!saved)
    #expect(await recorder.snapshot().events.isEmpty)
}

@MainActor @Test
func loadPublishesMenu() async throws {
    let category = MenuCategory(id: UUID(), name: "Pizze", sort: 1)
    let item = MenuItem(
        id: UUID(), categoryId: category.id, name: "Margherita", priceCents: 800,
        vatRate: 10, department: "pizzeria", variants: [], allergens: [],
        soldOut: false, sort: 1
    )
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [makeAuthoritativeLine()] }, print: { _, _ in }
    ))
    let model = SalaFlowModel(
        staff: makeStaff(),
        dependencies: salaDependencies(
            service: service,
            catalog: SalaCatalogStub(load: {
                emptyCatalog(categories: [category], items: [item])
            })
        )
    )

    await model.load()

    #expect(model.categories == [category])
    #expect(model.items == [item])
    #expect(model.lastError == nil)
}

/// Le stampanti si leggono quando si stampa: una aggiunta a servizio iniziato
/// deve ricevere la comanda successiva, e senza rete non si aspetta un elenco per
/// mettere in coda.
@Test
func liveSubmissionReadsActiveDevicesOnlyWhenItPrints() async {
    let devices = [DeviceConfiguration(
        id: UUID(uuidString: "00000000-0000-0000-0000-000000000333")!,
        name: "Pizzeria",
        kind: "receipt_printer",
        driver: "epson_epos",
        host: "127.0.0.1",
        department: "pizzeria",
        active: true
    )]
    let composed = SalaFlowRecorder()
    let builder = SalaFlowModel.LiveSubmissionBuilder(
        delivery: OrderDelivery.preview,
        activeDevices: { devices },
        buildRegistry: { rows in
            await composed.append(rows.map(\.name).joined(separator: ","))
            return HardwareHub()
        }
    )

    let service = await builder.makeService()
    #expect(await composed.events.isEmpty)

    let failure = OrderPrintFailure(department: "pizzeria", diagnosticDetail: "", job: OrderPrintTicket(
        department: "pizzeria", title: "TAVOLO 1", subtitle: "", lines: [], cutAtEnd: true))
    _ = await service.reprint([failure])
    _ = await service.reprint([failure])
    #expect(await composed.events == ["Pizzeria"])
}

@MainActor @Test
func loadFailureShowsExplicitError() async {
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [makeAuthoritativeLine()] }, print: { _, _ in }
    ))
    let model = SalaFlowModel(
        staff: makeStaff(),
        dependencies: salaDependencies(
            service: service,
            catalog: FailingSalaCatalog()
        )
    )

    await model.load()

    #expect(model.lastError == "Dati sala non caricati: Server non raggiungibile.")
}

@Test
func appSubmissionGateTimesOutInsteadOfHanging() async {
    let gate = SalaFlowGate()

    await #expect(throws: SalaFlowGateError.timeout) {
        try await gate.wait(timeout: .milliseconds(20))
    }
}

@MainActor @Test
func successfulLoadRetryClearsTheStaleFailure() async {
    let category = MenuCategory(id: UUID(), name: "Pizze", sort: 0)
    let menuItem = MenuItem(
        id: UUID(), categoryId: category.id, name: "Margherita", priceCents: 800,
        vatRate: 10, department: "pizzeria", variants: [], allergens: [],
        soldOut: false, sort: 0
    )
    let sequence = SalaFlowLoadSequence(catalog: emptyCatalog(
        categories: [category],
        items: [menuItem]
    ))
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in [makeAuthoritativeLine()] }, print: { _, _ in }
    ))
    let model = SalaFlowModel(
        staff: makeStaff(),
        dependencies: salaDependencies(
            service: service,
            catalog: sequence
        )
    )

    await model.load()
    #expect(model.lastError == "Dati sala non caricati: Server non raggiungibile.")

    await model.load()

    #expect(model.categories == [category])
    #expect(model.items == [menuItem])
    #expect(model.lastError == nil)
}

@MainActor @Test
func savedSubmissionWithPostSnapshotLinesStaysOnOrderAndExplainsRemainingDraft() async throws {
    let draft = makeDraft()
    let coffee = MenuItem(
        id: UUID(), categoryId: UUID(), name: "Caffè", priceCents: 120,
        vatRate: 10, department: "bar", variants: [], allergens: [],
        soldOut: false, sort: 0
    )
    let entered = SalaFlowGate()
    let release = SalaFlowGate()
    let orderID = UUID()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, _ in
            await entered.open()
            try await release.wait()
            return [makeAuthoritativeLine(orderID: orderID)]
        },
        print: { _, _ in }
    ))
    let model = makeModel(service: service)

    let send = Task { @MainActor in
        await model.send(draft: draft, table: makeTable(), covers: 2)
    }
    try await entered.wait()
    draft.add(coffee)
    await release.open()
    let saved = await send.value

    #expect(saved)
    #expect(draft.items.map(\.menuItemId) == [coffee.id])
    #expect(model.lastMessage == "Comanda salvata. Restano righe da inviare.")
    #expect(!SalaHomeNavigation.shouldDismissOrder(saved: saved, draftIsEmpty: draft.isEmpty))
    #expect(SalaHomeNavigation.shouldDismissOrder(saved: saved, draftIsEmpty: true))
}

@Test
func hhmmFormattingIsDeterministicForAnExplicitTimeZone() {
    let date = Date(timeIntervalSince1970: 55_384)
    let utc = TimeZone(secondsFromGMT: 0)!

    #expect(SalaFlowModel.hhmm(date, timeZone: utc) == "15:23")
}

@MainActor @Test
func failedPrintCanBeReprintedWithoutSendingTheOrderAgain() async throws {
    let recorder = SalaFlowRecorder()
    let shouldFailPrint = SalaFlowPrinterState()
    let service = OrderSubmissionService(dependencies: .init(
        submit: { _, _, _, _, lines in
            await recorder.append("submit")
            return lines.map {
                OrderLine(id: UUID(), orderId: UUID(), menuItemId: $0.menuItemId,
                          itemName: "Caffè", unitPriceCents: 150, department: "bar", vatRate: 10,
                          quantity: $0.quantity, variants: [], note: nil,
                          course: $0.course, status: .inviata, createdAt: Date())
            }
        },
        print: { department, job in
            if await shouldFailPrint.isFailing {
                await recorder.append("print-fail:\(department)", job: job)
                throw SalaFlowStubError.printer
            }
            await recorder.append("print-ok:\(department)", job: job)
        }
    ))
    let model = makeModel(service: service)

    let saved = await model.send(draft: makeDraft(), table: makeTable(), covers: 2)
    #expect(saved, "la comanda è a database anche se la carta non esce")
    #expect(model.lastPrintFailures.count == 1)
    #expect(model.lastError?.contains("stampa fallita") == true)

    // Carta sostituita, il cameriere tocca "Ristampa".
    await shouldFailPrint.stopFailing()
    await model.reprintFailedTickets()

    #expect(model.lastPrintFailures.isEmpty)
    #expect(model.lastError == nil)
    #expect(model.lastMessage == "Comanda ristampata.")
    let events = await recorder.snapshot().events
    #expect(events == ["submit", "print-fail:bar", "print-ok:bar"],
            "la ristampa non deve reinviare la comanda")
}

private actor SalaFlowPrinterState {
    private(set) var isFailing = true
    func stopFailing() { isFailing = false }
}

// MARK: - Canale del banco (Piano 17)

private actor ChannelRecorder {
    private(set) var calls: [String] = []
    func append(_ call: String) { calls.append(call) }
}

private struct ChannelSessionStub: OrderSessionData {
    let recorder: ChannelRecorder
    let orderID: UUID
    let priceList: UUID?
    var failure: OrderTakingDataFailure?

    func orderPriceList(orderID: UUID) async throws(OrderTakingDataFailure) -> UUID? { nil }
    func openOrder(
        tableID: UUID, covers: Int, waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID {
        await recorder.append("open:\(covers)")
        return orderID
    }
    func setOrderPriceList(
        orderID: UUID, priceListID: UUID?, staffID: UUID?
    ) async throws(OrderTakingDataFailure) {}
    func resolvePriceList(channel: OrderChannel) async throws(OrderTakingDataFailure) -> UUID? { nil }
    func setOrderChannel(
        orderID: UUID, channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? {
        if let failure { throw failure }
        await recorder.append("channel:\(orderID == self.orderID):\(channel.rawValue)")
        return priceList
    }
}

@MainActor
private func channelModel(session: ChannelSessionStub, overrides: [UUID: Int] = [:]) -> SalaFlowModel {
    SalaFlowModel(staff: makeStaff(), dependencies: .init(
        catalog: SalaCatalogStub(load: { emptyCatalog() }, overrides: { _ in overrides }),
        session: session,
        submission: SalaSubmissionStub(service: OrderSubmissionService(dependencies: .init(
            submit: { _, _, _, _, _ in [] }, print: { _, _ in }))),
        now: Date.init,
        timeZone: { .current }
    ))
}

@MainActor @Test
func asportoOpensTheOrderAndAppliesTheReturnedPriceList() async {
    let recorder = ChannelRecorder()
    let listino = UUID()
    let model = channelModel(session: ChannelSessionStub(recorder: recorder, orderID: UUID(), priceList: listino))
    let free = TavoloServito(tableId: UUID(), name: "Banco 1", orderId: nil, covers: nil)

    await model.changeChannel(.asporto, table: free)

    #expect(model.channel == .asporto)
    #expect(model.currentPriceListId == listino)
    #expect(model.lastError == nil)
    #expect(await recorder.calls == ["open:1", "channel:true:asporto"])
}

@MainActor @Test
func sameChannelDoesNothingAndARejectionKeepsTheOldOne() async {
    let recorder = ChannelRecorder()
    var session = ChannelSessionStub(recorder: recorder, orderID: UUID(), priceList: nil)
    let free = TavoloServito(tableId: UUID(), name: "Banco 1", orderId: UUID(), covers: 1)
    let quiet = channelModel(session: session)

    await quiet.changeChannel(.sala, table: free)
    #expect(await recorder.calls.isEmpty)

    session.failure = .rejected(code: "22023")
    let model = channelModel(session: session)
    await model.changeChannel(.asporto, table: free)

    #expect(model.channel == .sala)
    #expect(model.lastError?.hasPrefix("Canale non cambiato") == true)
}
