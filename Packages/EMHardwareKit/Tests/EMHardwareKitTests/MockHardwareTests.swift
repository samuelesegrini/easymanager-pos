import Testing
@testable import EMHardwareKit

@Suite("Mock hardware")
struct MockHardwareTests {
    @Test func mockPrintDeviceStoresPrintedDocuments() async throws {
        let printer = MockPrintDevice()
        let document = PrintDocument(title: "TAVOLO 3", lines: [.init(text: "Pane")])

        try await printer.print(document)

        #expect(await printer.printedDocuments() == [document])
    }

    @Test func mockFiscalDeviceIssuesProgressiveOutcomes() async throws {
        let fiscal = MockFiscalDevice(documentPrefix: "TEST")
        let receipt = FiscalReceipt(
            lines: [.init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 1)],
            payments: [.init(method: .contanti, amount: Money(cents: 120))]
        )

        let first = try await fiscal.receipt(receipt)
        let second = try await fiscal.receipt(receipt)

        #expect(first.documentNumber == "TEST-1")
        #expect(second.documentNumber == "TEST-2")
        #expect(await fiscal.issuedDocuments() == [.sale(receipt), .sale(receipt)])
    }

    @Test func unavailableMockDeviceThrowsConfiguredIssue() async {
        let printer = MockPrintDevice(status: .unavailable(.paperOut))

        await #expect(throws: HardwareIssue.paperOut) {
            try await printer.print(PrintDocument(title: "T", lines: []))
        }
    }

    @Test func mockScannerEmitsConfiguredCodesThenFinishes() async {
        let scanner = MockScanDevice(values: ["A", "B"])
        var values: [String] = []

        for await code in scanner.codes {
            values.append(code)
        }

        #expect(values == ["A", "B"])
    }
}
