import Testing
import EMHardwareKitTesting
import EMMoney
@testable import EMHardwareKit

/// Stampante spia: registra i documenti e, se richiesto, dichiara di non poter stampare.
actor SpyPrintDevice: PrintDevice {
    private var documents: [PrintDocument] = []
    private let configuredStatus: HardwareStatus

    nonisolated let id: HardwareDeviceID

    init(id: HardwareDeviceID = HardwareDeviceID("spy-print"), status: HardwareStatus = .ready) {
        self.id = id
        self.configuredStatus = status
    }

    func print(_ document: PrintDocument) async throws {
        switch configuredStatus {
        case .ready:
            documents.append(document)
        case .degraded(let issue), .unavailable(let issue):
            throw issue
        }
    }

    func printedTitles() -> [String] {
        documents.map(\.title)
    }

    nonisolated func status() async -> HardwareStatus {
        configuredStatus
    }
}

func document(_ title: String) -> PrintDocument {
    PrintDocument(title: title, lines: [.init(text: "riga")])
}

@Suite("Hub — instradamento")
struct HardwareHubRoutingTests {
    @Test func hubRoutesDocumentsToThePrintDeviceOfTheDepartment() async throws {
        let cucina = SpyPrintDevice(id: HardwareDeviceID("cucina"))
        let bar = SpyPrintDevice(id: HardwareDeviceID("bar"))
        let hub = HardwareHub()
        try await hub.registerPrintDevice(cucina, department: "cucina")
        try await hub.registerPrintDevice(bar, department: "bar")

        try await hub.print(document("ordine bar"), department: "bar")

        #expect(await bar.printedTitles() == ["ordine bar"])
        #expect(await cucina.printedTitles().isEmpty)
    }

    @Test func missingDepartmentIsATypedHardwareIssue() async {
        let hub = HardwareHub()
        await #expect(throws: HardwareIssue.self) {
            try await hub.print(document("ordine"), department: "pasticceria")
        }
    }

    @Test("Sostituire la stampante di un reparto non lascia in giro la vecchia")
    func replacingADepartmentDeviceForgetsTheOldOne() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("vecchia")), department: "cucina")
        try await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("nuova")), department: "cucina")

        #expect(await hub.registeredDeviceIDs == [HardwareDeviceID("nuova")])
    }

    @Test("Due dispositivi con lo stesso identificativo non entrano tutti e due")
    func duplicateIdentifiersAreRejected() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("epson")), department: "cucina")

        await #expect(throws: HardwareIssue.duplicateDeviceID(HardwareDeviceID("epson"))) {
            try await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("epson")), department: "bar")
        }
    }
}

@Suite("Hub — diagnostica")
struct HardwareHubDiagnosticsTests {
    @Test func diagnosticSnapshotContainsRegisteredDevices() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(SpyPrintDevice(id: HardwareDeviceID("kitchen")), department: "cucina")
        try await hub.registerPaymentDevice(MockPaymentDevice(id: HardwareDeviceID("pos")))

        let snapshot = await hub.diagnosticSnapshot()

        #expect(snapshot.entries.map(\.id).contains(HardwareDeviceID("kitchen")))
        #expect(snapshot.entries.map(\.id).contains(HardwareDeviceID("pos")))
        #expect(!snapshot.hasFailures)
    }

    @Test("La diagnostica riporta la stampante rotta come rotta")
    func snapshotReportsBrokenDevices() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(
            SpyPrintDevice(id: HardwareDeviceID("bar"), status: .unavailable(.paperOut)),
            department: "bar"
        )

        let snapshot = await hub.diagnosticSnapshot()

        #expect(snapshot.hasFailures)
        #expect(snapshot.entries.first?.status == .unavailable(.paperOut))
    }

    @Test("Lo stato di un identificativo mai registrato non è «pronto»")
    func statusOfAnUnknownDeviceIsNotReady() async {
        let hub = HardwareHub()
        let status = await hub.status(of: HardwareDeviceID("fantasma"))
        #expect(status == .unavailable(.deviceNotRegistered(HardwareDeviceID("fantasma"))))
    }
}

/// Stampante che dichiara quando entra e quando esce, per vedere se due comandi
/// si sovrappongono.
actor GlobalOverlapProbe {
    private var current = 0
    private(set) var maximum = 0

    func begin() {
        current += 1
        maximum = max(maximum, current)
    }

    func end() {
        current -= 1
    }
}

actor OverlapDetectingPrintDevice: PrintDevice {
    private(set) var maxConcurrent = 0
    private(set) var completed = 0
    private var current = 0
    private let globalProbe: GlobalOverlapProbe?

    nonisolated let id: HardwareDeviceID

    init(id: HardwareDeviceID, globalProbe: GlobalOverlapProbe? = nil) {
        self.id = id
        self.globalProbe = globalProbe
    }

    func print(_ document: PrintDocument) async throws {
        current += 1
        maxConcurrent = max(maxConcurrent, current)
        await globalProbe?.begin()
        // Una vera stampante ci mette del tempo: senza attesa non ci sarebbe
        // finestra in cui sovrapporsi, e il test passerebbe anche senza corsia.
        do {
            try await Task.sleep(for: .milliseconds(50))
        } catch {
            await globalProbe?.end()
            current -= 1
            throw error
        }
        await globalProbe?.end()
        current -= 1
        completed += 1
    }

    nonisolated func status() async -> HardwareStatus { .ready }
}

@Suite("Hub — corsia seriale per dispositivo")
struct HardwareHubLaneTests {
    @Test("Due comande alla stessa stampante non si intrecciano")
    func commandsToOneDeviceDoNotOverlap() async throws {
        let printer = OverlapDetectingPrintDevice(id: HardwareDeviceID("cucina"))
        let hub = HardwareHub()
        try await hub.registerPrintDevice(printer, department: "cucina")

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<6 {
                group.addTask {
                    try await hub.print(document("comanda \(index)"), department: "cucina")
                }
            }
            try await group.waitForAll()
        }

        #expect(await printer.maxConcurrent == 1, "due comandi si sono sovrapposti sulla stessa stampante")
        #expect(await printer.completed == 6, "non tutti i comandi hanno attraversato la corsia")
    }

    @Test("Stampanti diverse restano parallele")
    func commandsToDifferentDevicesStayParallel() async throws {
        let hub = HardwareHub()
        let overlap = GlobalOverlapProbe()
        let cucina = OverlapDetectingPrintDevice(
            id: HardwareDeviceID("cucina"), globalProbe: overlap
        )
        let bar = OverlapDetectingPrintDevice(
            id: HardwareDeviceID("bar"), globalProbe: overlap
        )
        try await hub.registerPrintDevice(cucina, department: "cucina")
        try await hub.registerPrintDevice(bar, department: "bar")

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await hub.print(document("c"), department: "cucina") }
            group.addTask { try await hub.print(document("b"), department: "bar") }
            try await group.waitForAll()
        }

        #expect(await overlap.maximum == 2, "cucina e bar si aspettano a vicenda")
        #expect(await cucina.completed == 1)
        #expect(await bar.completed == 1)
    }
}

/// Dispositivo che registra la sequenza dei comandi ricevuti, per vedere se due
/// sessioni si sono mescolate.
actor SequenceRecordingPrintDevice: PrintDevice {
    private(set) var received: [String] = []

    nonisolated let id = HardwareDeviceID("sequenza")

    func print(_ document: PrintDocument) async throws {
        received.append(document.title)
        // Fra un comando e il successivo di una stessa sessione c'è un'attesa:
        // è esattamente la finestra in cui, senza sessione, un altro entrerebbe.
        try await Task.sleep(for: .milliseconds(10))
    }

    nonisolated func status() async -> HardwareStatus { .ready }
}

@Suite("Hub — sessioni")
struct HardwareHubSessionTests {
    @Test("Due sessioni sullo stesso dispositivo non si mescolano")
    func sessionsDoNotInterleave() async throws {
        let printer = SequenceRecordingPrintDevice()
        let hub = HardwareHub()
        try await hub.registerPrintDevice(printer, department: "cucina")

        try await withThrowingTaskGroup(of: Void.self) { group in
            for etichetta in ["A", "B"] {
                group.addTask {
                    try await hub.withPrintDevice(department: "cucina") { device in
                        for passo in 1...3 {
                            try await device.print(document("\(etichetta)\(passo)"))
                        }
                    }
                }
            }
            try await group.waitForAll()
        }

        let ricevuti = await printer.received
        // Una sessione intera, poi l'altra. Non «A1 B1 A2 B2 A3 B3».
        #expect(ricevuti == ["A1", "A2", "A3", "B1", "B2", "B3"]
                || ricevuti == ["B1", "B2", "B3", "A1", "A2", "A3"],
                "le due sessioni si sono mescolate: \(ricevuti)")
    }
}

extension HardwareHubSessionTests {
    /// La controprova: senza sessione, gli stessi sei comandi si mescolano.
    ///
    /// Serve a dimostrare che il test qui sopra misura qualcosa. Un test che
    /// passa anche quando la garanzia non c'è non è un test, è una decorazione.
    @Test("Senza sessione gli stessi comandi si mescolano")
    func withoutASessionCommandsInterleave() async throws {
        let printer = SequenceRecordingPrintDevice()
        let hub = HardwareHub()
        try await hub.registerPrintDevice(printer, department: "cucina")

        try await withThrowingTaskGroup(of: Void.self) { group in
            for etichetta in ["A", "B"] {
                group.addTask {
                    for passo in 1...3 {
                        try await hub.print(document("\(etichetta)\(passo)"), department: "cucina")
                    }
                }
            }
            try await group.waitForAll()
        }

        let ricevuti = await printer.received
        #expect(ricevuti.count == 6)
        #expect(ricevuti != ["A1", "A2", "A3", "B1", "B2", "B3"])
        #expect(ricevuti != ["B1", "B2", "B3", "A1", "A2", "A3"])
    }
}
