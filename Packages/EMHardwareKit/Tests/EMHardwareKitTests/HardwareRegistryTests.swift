import Testing
@testable import EMHardwareKit

/// Stampante finta: registra i job invece di stamparli.
actor SpyPrinter: ReceiptPrinter {
    var printed: [PrintJob] = []
    let healthy: Bool
    init(healthy: Bool = true) { self.healthy = healthy }
    func print(_ job: PrintJob) async throws { printed.append(job) }
    func checkHealth() async throws {
        if !healthy { throw HardwareError.paperOut }
    }
}

func job(_ title: String) -> PrintJob {
    PrintJob(title: title, lines: [.init(text: "riga")])
}

@Test func routesJobsToThePrinterOfTheDepartment() async throws {
    let cucina = SpyPrinter(), bar = SpyPrinter()
    let registry = HardwareRegistry()
    await registry.registerPrinter(cucina, department: "cucina")
    await registry.registerPrinter(bar, department: "bar")

    let target = try await registry.receiptPrinter(department: "bar")
    try await target.print(job("ordine bar"))

    #expect(await bar.printed.map(\.title) == ["ordine bar"])
    #expect(await cucina.printed.isEmpty)
}

@Test func missingDepartmentIsAnErrorNotASilentDrop() async {
    let registry = HardwareRegistry()
    await #expect(throws: HardwareError.self) {
        _ = try await registry.receiptPrinter(department: "pasticceria")
    }
}

@Test func healthReportsEveryDeviceIncludingTheBrokenOnes() async throws {
    let registry = HardwareRegistry()
    await registry.registerPrinter(SpyPrinter(healthy: true), department: "cucina")
    await registry.registerPrinter(SpyPrinter(healthy: false), department: "bar")

    let health = await registry.allHealth()
    #expect(health["cucina"] == .ok)
    #expect(health["bar"] != .ok)
}
