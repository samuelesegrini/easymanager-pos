import Foundation
import Testing

/// La documentazione non deriva dai simboli: se un tipo pubblico esce dalla
/// landing, questo test se ne accorge prima di un lettore.
@Suite("Copertura DocC di EMMoney")
struct EMMoneyDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var doccURL: URL {
        packageURL.appending(path: "Sources/EMMoney/EMMoney.docc")
    }

    @Test("La landing cita l'API pubblica")
    func landingCoversPublicAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMMoney.md"), encoding: .utf8)
        #expect(landing.contains("``Money``"))
        #expect(landing.contains("``Money/multiplied(by:)``"))
        #expect(landing.contains("<doc:MoneyEFormati>"))
    }

    @Test("Gli articoli usano Panoramica e Topics")
    func articlesUseExpectedHeadings() throws {
        for article in ["EMMoney.md", "MoneyEFormati.md"] {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Panoramica"), "\(article) deve usare Panoramica")
            #expect(text.contains("## Topics"), "\(article) deve esporre Topics")
        }
    }

    @Test("Nessun link a simboli di altri moduli")
    func noCrossModuleSymbolLinks() throws {
        // DocC risolve solo i simboli del proprio modulo: un ``FiscalReceipt``
        // qui dentro diventa un warning, e i warning nella documentazione
        // vengono ignorati finché non li ignora anche chi legge.
        let stranieri = ["FiscalReceipt", "PrintDocument", "HardwareHub", "HardwareIssue", "FiscalDevice"]
        for file in try FileManager.default.contentsOfDirectory(atPath: doccURL.path) where file.hasSuffix(".md") {
            let text = try String(contentsOf: doccURL.appending(path: file), encoding: .utf8)
            for simbolo in stranieri {
                #expect(!text.contains("``\(simbolo)``"), "\(file) linka \(simbolo), che vive in un altro modulo")
            }
        }
    }
}
