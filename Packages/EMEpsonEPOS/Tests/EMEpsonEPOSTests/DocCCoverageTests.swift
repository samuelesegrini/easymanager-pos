import Foundation
import Testing

/// La documentazione di questo pacchetto ha nominato per due rinomine di fila
/// quattro tipi che non esistevano — `EpsonReceiptPrinter`,
/// `EpsonFiscalRegister`, `ReceiptPrinter`, `HardwareError`. Nessuno se n'è
/// accorto perché niente la guardava. Adesso qualcosa la guarda.
@Suite("Copertura DocC di EMEpsonEPOS")
struct EMEpsonEPOSDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var doccURL: URL {
        packageURL.appending(path: "Sources/EMEpsonEPOS/EMEpsonEPOS.docc")
    }

    private var sourceURL: URL {
        packageURL.appending(path: "Sources/EMEpsonEPOS")
    }

    @Test("Ogni simbolo linkato dalla documentazione esiste davvero")
    func everyLinkedSymbolExists() throws {
        let sorgenti = try FileManager.default
            .contentsOfDirectory(atPath: sourceURL.path)
            .filter { $0.hasSuffix(".swift") }
            .map { try String(contentsOf: sourceURL.appending(path: $0), encoding: .utf8) }
            .joined(separator: "\n")

        for file in try FileManager.default.contentsOfDirectory(atPath: doccURL.path)
        where file.hasSuffix(".md") {
            let text = try String(contentsOf: doccURL.appending(path: file), encoding: .utf8)
            for match in text.matches(of: /``([A-Za-z][A-Za-z0-9]*)``/) {
                let simbolo = String(match.output.1)
                // Il nome del modulo è un riferimento DocC legittimo — è il
                // titolo della landing — e non un tipo.
                if simbolo == "EMEpsonEPOS" { continue }
                #expect(
                    sorgenti.contains("struct \(simbolo)") || sorgenti.contains("enum \(simbolo)")
                        || sorgenti.contains("actor \(simbolo)") || sorgenti.contains("class \(simbolo)")
                        || sorgenti.contains("protocol \(simbolo)"),
                    "\(file) linka ``\(simbolo)``, che in questo modulo non esiste"
                )
            }
        }
    }

    @Test("La landing cita i due driver")
    func landingCoversBothDrivers() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMEpsonEPOS.md"), encoding: .utf8)
        #expect(landing.contains("``EpsonPrintDevice``"))
        #expect(landing.contains("``EpsonFiscalDevice``"))
        #expect(landing.contains("<doc:DriverEpson>"))
    }

    @Test("I driver dichiarano stato e identificativo")
    func driversDeclareStatusAndIdentity() throws {
        // Il default che rispondeva `.ready` al posto del dispositivo non c'è
        // più, ma un driver può sempre tornare a non implementare `status()` —
        // solo che adesso non compilerebbe. Questo test guarda l'altra metà:
        // che l'identificativo continui a derivare dall'**host** e non dal nome
        // del tipo, perché su quello l'hub serializza i comandi.
        for file in ["EpsonReceiptPrinter.swift", "EpsonFiscalRegister.swift"] {
            let text = try String(contentsOf: sourceURL.appending(path: file), encoding: .utf8)
            #expect(text.contains("func status() async -> HardwareStatus"), "\(file) non dichiara status()")
            #expect(text.contains("HardwareDeviceID(\"epson-"), "\(file) non deriva l'identificativo dall'host")
            #expect(text.contains("HardwareEndpoint(hostAndPort: host)"), "\(file) non espone l'endpoint")
        }
    }
}
