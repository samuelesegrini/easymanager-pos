import Foundation
import Testing

@Suite("Copertura DocC")
struct DocCCoverageTests {
    private let doccURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/EMCheckout/EMCheckout.docc")

    private var sourcesURL: URL {
        doccURL.deletingLastPathComponent()
    }

    /// Ogni tipo e funzione `public` dev'essere curato nella pagina principale.
    ///
    /// L'elenco si legge dai sorgenti invece di essere scritto a mano: la lista
    /// precedente ne copriva 43 su 81, e nessuno se ne accorgeva quando la
    /// superficie cambiava. Cosi' il test non puo' andare fuori sincrono.
    @Test("La pagina principale cura ogni simbolo pubblico")
    func landingPageCoversPublicCheckoutAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMCheckout.md"), encoding: .utf8)
        let declaration = /^public (?:struct|enum|final class|actor|protocol|func) ([A-Za-z_][A-Za-z0-9_]*)/

        var missing: [String] = []
        for file in try FileManager.default.contentsOfDirectory(at: sourcesURL, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            // I file dietro trait sono curati come codice dall'altro test: nella
            // build predefinita quei simboli non esistono e il link non risolve.
            guard !source.hasPrefix("#if ") else { continue }
            for line in source.split(separator: "\n") {
                guard let match = line.prefixMatch(of: declaration) else { continue }
                let symbol = String(match.1)
                if !landing.contains("``\(symbol)") {
                    missing.append(symbol)
                }
            }
        }

        #expect(missing.isEmpty, "Non curati nella pagina principale: \(missing.sorted().joined(separator: ", "))")
    }

    /// L'API dietro trait va citata, ma **non** come link simbolo.
    ///
    /// Nella build predefinita i trait sono spenti e quei simboli non esistono:
    /// un ``link`` non si risolve e DocC emette un warning. Vanno scritti come
    /// codice, nella sezione in prosa che spiega la superficie opzionale.
    @Test("L'API dietro trait e' citata come codice, non come link simbolo")
    func traitGatedSymbolsAreMentionedWithoutSymbolLinks() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMCheckout.md"), encoding: .utf8)
        let traitGated = [
            "FiscalReceiptDiagnostics",
            "diagnostics(for:)",
            "MockCheckoutFiscalDevice",
            "MockCheckoutPaymentDevice",
            "MockCheckoutScanDevice",
            "CheckoutPreviewFixture",
            "CheckoutPreviewView",
        ]

        for symbol in traitGated {
            #expect(landing.contains("`\(symbol)`"), "Manca \(symbol) nella superficie opzionale")
            #expect(
                !landing.contains("``\(symbol)``"),
                "\(symbol) e' dietro un trait: come link simbolo DocC non lo risolve"
            )
        }
    }

    @Test("Gli articoli italiani usano Panoramica e la sezione Topics richiesta da DocC")
    func italianArticlesUseItalianOverviewAndDocCTopicsKeyword() throws {
        let italianArticles = [
            "EMCheckout.md",
            "ContrattiDiIntegrazione.md",
            "DiagnosticaFiscale.md",
            "DividereIlConto.md",
            "FiscalitaEReparti.md",
            "IlCicloDelConto.md",
            "SospesiEDocumentoDiSaldo.md",
        ]

        for article in italianArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Panoramica"), "\(article) deve usare il titolo italiano Panoramica")
            #expect(text.contains("## Topics"), "\(article) deve mantenere il keyword DocC Topics")
            #expect(!text.contains("## Overview"), "\(article) non deve mescolare Overview in una pagina italiana")
        }
    }

    @Test("Gli articoli inglesi restano inglesi")
    func englishArticlesStayEnglish() throws {
        let englishArticles = [
            "EMCheckoutEnglish.md",
            "CheckoutAPIMapEnglish.md",
        ]

        for article in englishArticles {
            let text = try String(contentsOf: doccURL.appending(path: article), encoding: .utf8)
            #expect(text.contains("## Overview"), "\(article) deve restare in inglese")
            #expect(text.contains("## Topics"), "\(article) deve mantenere il keyword DocC Topics")
            #expect(!text.contains("## Panoramica"), "\(article) non deve mescolare titoli italiani")
        }
    }
}
