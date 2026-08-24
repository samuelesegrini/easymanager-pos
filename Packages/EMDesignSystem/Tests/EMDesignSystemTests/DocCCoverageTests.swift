import Foundation
import Testing

/// La documentazione non deriva dai simboli: se un tipo pubblico esce dalla
/// landing, questo test se ne accorge prima di un lettore.
///
/// Serviva più che altrove: il catalogo `.docc` di questo pacchetto non era
/// dichiarato fra le `resources`, quindi SwiftPM lo scartava come file
/// «unhandled» e DocC pubblicava solo il dump dei simboli. Con nessuno che
/// risolveva i link, la landing è rimasta ferma a tre simboli su ventidue senza
/// che niente lo dicesse.
@Suite("Copertura DocC di EMDesignSystem")
struct EMDesignSystemDocCCoverageTests {
    private let packageURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private var sourcesURL: URL {
        packageURL.appending(path: "Sources/EMDesignSystem")
    }

    private var doccURL: URL {
        sourcesURL.appending(path: "EMDesignSystem.docc")
    }

    /// I tipi pubblici **di primo livello** dichiarati nei sorgenti.
    ///
    /// Si leggono dal file invece di elencarli qui: un elenco a mano è la stessa
    /// cosa che questo test esiste per non fidarsi.
    ///
    /// I tipi annidati — `EMColorToken.RGB`, `EMMoneyText.Stile`,
    /// `EMStatusBadge.Size` — restano fuori: DocC li mostra già sulla pagina del
    /// tipo che li contiene, ed elencarli anche nei Topics li duplicherebbe. È
    /// per questo che conta la colonna: `public` a inizio riga è di primo
    /// livello, rientrato è annidato.
    private func tipiPubblici() throws -> Set<String> {
        var trovati: Set<String> = []
        let parole = ["struct", "enum", "protocol", "class", "actor"]
        let files = try FileManager.default.contentsOfDirectory(atPath: sourcesURL.path)
        for file in files where file.hasSuffix(".swift") {
            let text = try String(
                contentsOf: sourcesURL.appending(path: file), encoding: .utf8
            )
            for riga in text.split(separator: "\n") where riga.hasPrefix("public ") {
                let pezzi = riga.split(separator: " ", omittingEmptySubsequences: true)
                    .map(String.init)
                // `extension` non dichiara un tipo di questo modulo: estende altro.
                guard pezzi.count > 2, parole.contains(pezzi[1]) else { continue }
                let nome = pezzi[2].prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                if !nome.isEmpty { trovati.insert(String(nome)) }
            }
        }
        return trovati
    }

    @Test("La landing cita ogni tipo pubblico")
    func landingCoversEveryPublicType() throws {
        let landing = try String(
            contentsOf: doccURL.appending(path: "EMDesignSystem.md"), encoding: .utf8
        )
        for tipo in try tipiPubblici().sorted() {
            #expect(
                landing.contains("``\(tipo)``"),
                "\(tipo) è pubblico ma non compare nella landing"
            )
        }
    }

    @Test("La landing usa Panoramica e Topics")
    func landingUsesExpectedHeadings() throws {
        let landing = try String(
            contentsOf: doccURL.appending(path: "EMDesignSystem.md"), encoding: .utf8
        )
        #expect(landing.contains("## Panoramica"))
        #expect(landing.contains("## Topics"))
    }

    @Test("Nessun link a simboli di altri moduli")
    func noCrossModuleSymbolLinks() throws {
        // DocC risolve solo i simboli del proprio modulo: un ``Money`` qui
        // dentro diventa un warning, e i warning nella documentazione vengono
        // ignorati finché non li ignora anche chi legge.
        let stranieri = [
            "Money", "AdminDataFailure", "EMCoreError", "HardwareIssue",
            "CheckoutFailure", "FiscalReceipt", "Order", "MenuItem"
        ]
        let files = try FileManager.default.contentsOfDirectory(atPath: doccURL.path)
        for file in files where file.hasSuffix(".md") {
            let text = try String(contentsOf: doccURL.appending(path: file), encoding: .utf8)
            for simbolo in stranieri {
                #expect(
                    !text.contains("``\(simbolo)``"),
                    "\(file) linka \(simbolo), che vive in un altro modulo"
                )
            }
        }
    }
}
