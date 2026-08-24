import Foundation
import Testing
import EMHardwareKitTesting
import EMMoney
@testable import EMHardwareKit

// Le regressioni dell'audit del 22 agosto 2026.
//
// Ognuna di queste è nata come **accusa**: un test scritto contro il codice di
// allora, che falliva. Le sette prove originali sono riportate nel documento
// `docs/analisi/2026-08-22-audit-emhardwarekit.md`; qui restano nella forma che
// il codice corretto deve mantenere.
//
// Una delle sette non è potuta rimanere un test, ed è la vittoria più grossa:
// il doppio che riproduceva la forma del driver Epson — override di
// `checkHealth()`, nessun `status()` — **non compila più**. `status()` è un
// requisito senza default, quindi un driver che non dichiara il proprio stato è
// un errore di compilazione invece di una stampante che risulta pronta per
// sempre. Non si può scrivere un test per il codice che non si può scrivere.

/// Un driver con la forma del vero `EpsonPrintDevice`, aggiornato al contratto
/// nuovo: dichiara identificativo, endpoint e stato: le tre cose che prima
/// arrivavano da un default e mentivano.
struct EpsonShapedPrintDevice: PrintDevice {
    let host: String
    let broken: Bool

    init(host: String = "10.0.0.5", broken: Bool = false) {
        self.host = host
        self.broken = broken
    }

    var id: HardwareDeviceID { HardwareDeviceID("epson-print-\(host)") }
    var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    func print(_ document: PrintDocument) async throws {
        if broken { throw HardwareIssue.paperOut }
    }

    func status() async -> HardwareStatus {
        broken ? .unavailable(.paperOut) : .ready
    }
}

@Suite("Regressioni dell'audit — onestà dello stato")
struct AuditStatusRegressions {
    @Test("Una stampante rotta risulta rotta in diagnostica")
    func brokenPrinterIsReportedAsBroken() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(EpsonShapedPrintDevice(broken: true), department: "cucina")

        let snapshot = await hub.diagnosticSnapshot()

        #expect(snapshot.hasFailures, "una stampante senza carta risulta pronta")
        #expect(snapshot.entries.first?.status == .unavailable(.paperOut))
    }

    @Test("Una stampante rotta non è pronta in readiness")
    func brokenPrinterIsNotReady() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(EpsonShapedPrintDevice(broken: true), department: "cucina")

        let readiness = await hub.readiness(for: [.printDocument(department: "cucina")])

        #expect(!readiness.isReady, "il checkout darebbe il via a una comanda che non si stampa")
        #expect(readiness.blockingIssues == [.paperOut])
    }

    @Test("Un comando invalida lo stato messo in cache")
    func aCommandInvalidatesTheCachedStatus() async throws {
        /// Stampante che finisce la carta dopo la prima stampa.
        actor FailingAfterFirstPrint: PrintDevice {
            private var printed = 0
            nonisolated let id = HardwareDeviceID("consuma-rotolo")

            func print(_ document: PrintDocument) async throws {
                printed += 1
            }

            func status() async -> HardwareStatus {
                printed == 0 ? .ready : .unavailable(.paperOut)
            }
        }

        let hub = HardwareHub(statusCacheDuration: .seconds(60))
        try await hub.registerPrintDevice(FailingAfterFirstPrint(), department: "cucina")

        #expect(await hub.status(of: HardwareDeviceID("consuma-rotolo")) == .ready)
        try await hub.print(document("comanda"), department: "cucina")

        // Senza invalidazione la cache risponderebbe «pronto» per un minuto,
        // mentre il rotolo è finito da un pezzo.
        #expect(await hub.status(of: HardwareDeviceID("consuma-rotolo")) == .unavailable(.paperOut))
    }
}

@Suite("Regressioni dell'audit — identità e diagnostica")
struct AuditIdentityRegressions {
    @Test("Due stampanti di reparti diversi non condividono l'identificativo")
    func twoPrintersDoNotShareAnIdentity() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(EpsonShapedPrintDevice(host: "10.0.0.5"), department: "cucina")
        try await hub.registerPrintDevice(EpsonShapedPrintDevice(host: "10.0.0.7"), department: "bar")

        let snapshot = await hub.diagnosticSnapshot()

        #expect(Set(snapshot.entries.map(\.id)).count == 2, "cucina e bar hanno lo stesso identificativo hardware")
    }

    @Test("La diagnostica mostra dove sta il dispositivo")
    func diagnosticsShowTheEndpoint() async throws {
        let hub = HardwareHub()
        try await hub.registerPrintDevice(EpsonShapedPrintDevice(host: "10.0.0.5"), department: "cucina")

        let snapshot = await hub.diagnosticSnapshot()
        let entry = snapshot.entries.first { $0.key == "cucina" }

        #expect(entry?.endpoint?.description == "10.0.0.5", "il pannello dispositivi non mostra l'host")
    }
}

@Suite("Regressioni dell'audit — flusso dello scanner")
struct AuditScannerRegressions {
    @Test("Aprire una sessione di scansione è una chiamata, non un accesso")
    func scanningIsAnExplicitCall() async {
        let scanner = MockScanDevice(values: ["A", "B"])

        // `scan()` è un metodo: si vede che ha un effetto. Da proprietà
        // calcolata, `for await code in scanner.codes` accendeva la fotocamera
        // senza che nella riga si vedesse una chiamata, e un secondo accesso
        // uccideva in silenzio il primo lettore.
        var letti: [String] = []
        for await code in scanner.scan() { letti.append(code) }

        #expect(letti == ["A", "B"])
    }
}
