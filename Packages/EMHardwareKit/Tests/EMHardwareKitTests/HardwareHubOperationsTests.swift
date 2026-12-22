import Testing
import EMHardwareKitTesting
import EMMoney
@testable import EMHardwareKit

@Suite("Operazioni HardwareHub")
struct HardwareHubOperationsTests {
    @Test func hubPrintOperationRoutesToDepartmentDevice() async throws {
        let hub = HardwareHub()
        let printer = MockPrintDevice()
        let document = PrintDocument(title: "CUCINA", lines: [.init(text: "Pasta", quantity: 1)])
        try await hub.registerPrintDevice(printer, department: "cucina")

        try await hub.print(document, department: "cucina")

        #expect(await printer.printedDocuments() == [document])
    }

    @Test func hubPaymentOperationUsesRegisteredTerminal() async throws {
        let hub = HardwareHub()
        try await hub.registerPaymentDevice(MockPaymentDevice(outcome: .approved(reference: "CARD-1")))

        let outcome = try await hub.pay(Money(cents: 4200))

        #expect(outcome == .approved(reference: "CARD-1"))
    }

    @Test func hubScanCodesReturnsConfiguredScannerStream() async throws {
        let hub = HardwareHub()
        try await hub.registerScanDevice(MockScanDevice(values: ["A1", "B2"]))

        let stream = try await hub.scanCodes()
        var values: [String] = []
        for await code in stream {
            values.append(code)
        }

        #expect(values == ["A1", "B2"])
    }

    @Test func hubOperationMissingDeviceThrowsTypedIssue() async throws {
        let hub = HardwareHub()

        await #expect(throws: HardwareIssue.self) {
            _ = try await hub.pay(Money(cents: 100))
        }
    }
}

/// Una stampante spenta: chi le chiede lo stato aspetta il timeout.
private actor StampanteSpenta: PrintDevice {
    nonisolated let id = HardwareDeviceID("spenta")
    private(set) var domande = 0
    func print(_ document: PrintDocument) async throws { throw HardwareIssue.notReachable(endpoint: "spenta") }
    func status() async -> HardwareStatus {
        domande += 1
        return .unavailable(.notReachable(endpoint: "spenta"))
    }
}

@Suite("Cassetto e destinazioni di stampa")
struct HubDrawerAndRoutingTests {
    @Test("Sapere cosa è configurato non interroga la rete")
    func configurationIsKnownWithoutAskingTheDevice() async throws {
        let hub = HardwareHub()
        let stampante = StampanteSpenta()
        try await hub.registerPrintDevice(stampante, department: "bar")

        #expect(await hub.hasDevice(role: .productionPrint))
        #expect(await !hub.hasDevice(role: .payment))
        #expect(await hub.capabilities(role: .productionPrint) == [.printDocument])
        #expect(await stampante.domande == 0)
    }

    @Test("Il cassetto si apre dal dispositivo a cui è collegato")
    func theDrawerOpensFromItsDevice() async throws {
        let hub = HardwareHub()
        let stampante = MockPrintDevice(id: HardwareDeviceID("cassa"))
        try await hub.registerPrintDevice(stampante, department: "bar")
        #expect(await !hub.hasCashDrawer)
        await #expect(throws: HardwareIssue.self) { try await hub.openCashDrawer() }

        try await hub.assignCashDrawer(to: stampante.id)
        try await hub.openCashDrawer()

        #expect(await stampante.openedDrawerCount() == 1)
    }

    @Test("Una stampante sola serve un reparto e i preconti")
    func onePrinterServesTwoDestinations() async throws {
        let hub = HardwareHub()
        let stampante = MockPrintDevice(id: HardwareDeviceID("cassa"))
        try await hub.registerPrintDevice(stampante, department: "bar")
        try await hub.routePrints(for: "preconto", to: stampante)

        try await hub.print(PrintDocument(title: "A", lines: []), department: "bar")
        try await hub.print(PrintDocument(title: "B", lines: []), department: "preconto")

        #expect(await stampante.printedDocuments().map(\.title) == ["A", "B"])
    }
}
