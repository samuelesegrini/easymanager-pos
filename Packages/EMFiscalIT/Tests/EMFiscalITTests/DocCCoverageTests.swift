import Foundation
import Testing

@Suite("Copertura DocC di EMFiscalIT")
struct EMFiscalITDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var doccURL: URL {
        packageURL.appending(path: "Sources/EMFiscalIT/EMFiscalIT.docc")
    }

    private var sourceURL: URL {
        packageURL.appending(path: "Sources/EMFiscalIT")
    }

    @Test("La landing cita l'API fiscale pubblica")
    func landingCoversPublicAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMFiscalIT.md"), encoding: .utf8)
        for simbolo in ["FiscalReceipt", "FiscalRefund", "FiscalPayment", "HardwareFiscalDocument",
                        "PaymentMethod", "FiscalOutcome", "FiscalTransmission", "FiscalDevice"] {
            #expect(landing.contains("``\(simbolo)``"), "Manca \(simbolo) nella landing DocC")
        }
    }

    @Test("Gli articoli usano Panoramica e Topics")
    func articlesUseExpectedHeadings() throws {
        for article in ["EMFiscalIT.md", "FiscalitaEDispositivi.md"] {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Panoramica"), "\(article) deve usare Panoramica")
            #expect(text.contains("## Topics"), "\(article) deve esporre Topics")
        }
    }

    @Test("Nessun link a simboli di altri moduli")
    func noCrossModuleSymbolLinks() throws {
        let stranieri = ["HardwareHub", "HardwareIssue", "Money", "HardwareDevice",
                         "HardwareStatus", "HardwareRole", "HardwareCapability"]
        for file in try FileManager.default.contentsOfDirectory(atPath: doccURL.path) where file.hasSuffix(".md") {
            let text = try String(contentsOf: doccURL.appending(path: file), encoding: .utf8)
            for simbolo in stranieri {
                #expect(!text.contains("``\(simbolo)``"), "\(file) linka \(simbolo), che vive in un altro modulo")
            }
        }
    }

    @Test("Il vocabolario fiscale sta in un file suo")
    func fiscalVocabularyStaysSeparate() throws {
        let routing = try String(contentsOf: sourceURL.appending(path: "FiscalRouting.swift"), encoding: .utf8)
        // Il ruolo e le capability fiscali si dichiarano qui, estendendo le
        // struct del kit hardware: se tornassero a essere `case` di un enum di
        // là, questo pacchetto non potrebbe più stare fuori.
        #expect(routing.contains("static let fiscal = HardwareRole"))
        #expect(routing.contains("static let fiscalSale = HardwareCapability"))
    }
}
