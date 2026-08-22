import Testing
import EMHardwareKitTesting
import EMMoney
@testable import EMHardwareKit

@Suite("Mock hardware")
struct MockHardwareTests {
    @Test func mockPrintDeviceStoresPrintedDocuments() async throws {
        let printer = MockPrintDevice()
        let document = PrintDocument(title: "TAVOLO 3", lines: [.init(text: "Pane")])

        try await printer.print(document)

        #expect(await printer.printedDocuments() == [document])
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

        for await code in scanner.scan() {
            values.append(code)
        }

        #expect(values == ["A", "B"])
    }
}
