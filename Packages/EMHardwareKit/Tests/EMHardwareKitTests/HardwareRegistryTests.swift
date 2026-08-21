import Testing
@testable import EMHardwareKit

actor SpyPrintDevice: PrintDevice {
    private var documents: [PrintDocument] = []
    private let configuredStatus: HardwareStatus

    let id: HardwareDeviceID

    init(id: HardwareDeviceID = HardwareDeviceID("spy-print"), status: HardwareStatus = .ready) {
        self.id = id
        self.configuredStatus = status
    }

    func print(_ document: PrintDocument) async throws {
        try await checkHealth()
        documents.append(document)
    }

    func printedTitles() -> [String] {
        documents.map(\.title)
    }

    func status() async -> HardwareStatus {
        configuredStatus
    }
}

func document(_ title: String) -> PrintDocument {
    PrintDocument(title: title, lines: [.init(text: "riga")])
}

@Test func hubRoutesDocumentsToThePrintDeviceOfTheDepartment() async throws {
    let cucina = SpyPrintDevice(id: HardwareDeviceID("cucina"))
    let bar = SpyPrintDevice(id: HardwareDeviceID("bar"))
    let hub = HardwareHub()
    await hub.registerPrintDevice(cucina, department: "cucina")
    await hub.registerPrintDevice(bar, department: "bar")

    let target = try await hub.printDevice(department: "bar")
    try await target.print(document("ordine bar"))

    #expect(await bar.printedTitles() == ["ordine bar"])
    #expect(await cucina.printedTitles().isEmpty)
}

@Test func missingDepartmentIsATypedHardwareIssue() async {
    let hub = HardwareHub()
    await #expect(throws: HardwareIssue.self) {
        _ = try await hub.printDevice(department: "pasticceria")
    }
}

@Test func healthReportsEveryPrintDeviceIncludingBrokenOnes() async {
    let hub = HardwareHub()
    await hub.registerPrintDevice(SpyPrintDevice(status: .ready), department: "cucina")
    await hub.registerPrintDevice(
        SpyPrintDevice(status: .unavailable(.paperOut)),
        department: "bar"
    )

    let health = await hub.allHealth()
    #expect(health["cucina"] == .ok)
    #expect(health["bar"] != .ok)
}

@Test func diagnosticSnapshotContainsRegisteredDevices() async {
    let hub = HardwareHub()
    await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("kitchen")), department: "cucina")
    await hub.registerPaymentDevice(MockPaymentDevice(id: HardwareDeviceID("pos")))

    let snapshot = await hub.diagnosticSnapshot()

    #expect(snapshot.entries.map(\.id).contains(HardwareDeviceID("kitchen")))
    #expect(snapshot.entries.map(\.id).contains(HardwareDeviceID("pos")))
    #expect(!snapshot.hasFailures)
}

@Test func legacyRegistryBridgeRoutesToHardwareHub() async throws {
    let registry = HardwareRegistry()
    let printer = SpyPrintDevice()
    await registry.registerPrinter(printer, department: "cucina")

    let target = try await registry.receiptPrinter(department: "cucina")
    try await target.print(document("legacy route"))

    #expect(await printer.printedTitles() == ["legacy route"])
}
