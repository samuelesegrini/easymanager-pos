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
