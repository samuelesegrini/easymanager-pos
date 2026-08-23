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
    ///
    /// **I membri dei blocchi `public extension` contano come gli altri.** Prima
    /// non contavano: la ricerca voleva la parola `public` a inizio riga, e
    /// dentro `public extension CheckoutModel { func settle() … }` quella parola
    /// non c'e' — il membro eredita la visibilita' dal blocco. Il risultato era
    /// che il test copriva con rigore i tipi di dato, cioe' la parte inerte
    /// della superficie, ed era cieco su tutto cio' che il pacchetto *fa*:
    /// battere uno scontrino, incassare, annullare un pagamento, riscattare
    /// punti. Trentatre' simboli, di cui uno solo curato, e la suite verde.
    @Test("La pagina principale cura ogni simbolo pubblico")
    func landingPageCoversPublicCheckoutAPI() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMCheckout.md"), encoding: .utf8)
        let declaration = /^public (?:struct|enum|final class|actor|protocol|func) ([A-Za-z_][A-Za-z0-9_]*)/
        let publicExtension = /^public extension ([A-Za-z_][A-Za-z0-9_]*)/
        // Solo i membri a un livello di rientro: piu' dentro si e' nel corpo di
        // una funzione, dove `var` e `func` sono dettagli privati.
        let member = /^    (?:func|var) ([A-Za-z_][A-Za-z0-9_]*)/

        var missing: [String] = []
        for file in try FileManager.default.contentsOfDirectory(at: sourcesURL, includingPropertiesForKeys: nil)
        where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            // I file dietro trait sono curati come codice dall'altro test: nella
            // build predefinita quei simboli non esistono e il link non risolve.
            guard !source.hasPrefix("#if ") else { continue }

            /// Il tipo del `public extension` in corso, se siamo dentro a uno.
            var esteso: String?
            for line in source.split(separator: "\n") {
                if let match = line.prefixMatch(of: declaration) {
                    let symbol = String(match.1)
                    if !landing.contains("``\(symbol)") {
                        missing.append(symbol)
                    }
                }

                // Una parentesi chiusa in colonna zero chiude il blocco: qui i
                // file sono formattati cosi', e contare le graffe si romperebbe
                // sulla prima che compare dentro una stringa.
                if line == "}" {
                    esteso = nil
                } else if let match = line.prefixMatch(of: publicExtension) {
                    esteso = String(match.1)
                } else if line.starts(with: "extension ") || line.starts(with: "internal extension ") {
                    esteso = nil
                } else if let tipo = esteso, let match = line.prefixMatch(of: member) {
                    let symbol = "\(tipo)/\(match.1)"
                    if !landing.contains("``\(symbol)") {
                        missing.append(symbol)
                    }
                }
            }
        }

        #expect(missing.isEmpty, "Non curati nella pagina principale: \(missing.sorted().joined(separator: ", "))")
    }

    /// L'API dietro trait va citata, ma **non** come link simbolo.
    ///
    /// Nella build predefinita il trait è spento e quei simboli non esistono; i
    /// tipi di `EMCheckoutTesting` vivono in un altro modulo. In entrambi i casi
    /// un ``link`` non si risolve e DocC emette un warning: vanno scritti come
    /// codice, nella sezione in prosa che spiega la superficie opzionale.
    @Test("L'API opzionale e' citata come codice, non come link simbolo")
    func traitGatedSymbolsAreMentionedWithoutSymbolLinks() throws {
        let landing = try String(contentsOf: doccURL.appending(path: "EMCheckout.md"), encoding: .utf8)
        let traitGated = [
            "FiscalReceiptDiagnostics",
            "diagnostics(for:)",
            "MockCheckoutFiscalDevice",
            "MockCheckoutPaymentDevice",
            "MockCheckoutScanDevice",
            "CheckoutPreviewFixture",
            "InMemoryCheckoutStore",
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
            "ScontoEMancia.md",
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
