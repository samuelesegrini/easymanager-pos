import Foundation
import EMCoreDomain

/// I fogli che si stampano su carta da ufficio, o si salvano in PDF: il foglio
/// del servizio e l'elenco degli allergeni.
///
/// Escono come HTML semplice perché `UIMarkupTextPrintFormatter` impagina da sé
/// e legge poco CSS: tabelle, bordi e grassetto, niente colori.
enum Fogli {
    /// Il testo dei fogli è in italiano, e le date anche se il dispositivo non lo è.
    private static let lingua = Locale(identifier: "it_IT")

    static func servizio(_ foglio: FoglioServizio, giorno: Date, locale: String) -> String {
        let righe = foglio.arrivi.map { riga in
            """
            <tr><td>\(testo(ora(riga.startsAt)))</td>\
            <td><b>\(testo(riga.customerName))</b>\(etichette(riga))</td>\
            <td align="right">\(riga.covers)</td>\
            <td>\(testo(FoglioServizio.tavolo(riga)))</td>\
            <td>\(note(riga))</td></tr>
            """
        }
        return pagina(
            titolo: "Servizio di \(giorno.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(lingua)))",
            locale: locale,
            corpo: """
            <p>\(foglio.arrivi.count) prenotazioni, \(foglio.coperti) coperti\
            \(foglio.senzaTavolo == 0 ? "" : ", \(foglio.senzaTavolo) senza tavolo")</p>
            <table border="1" cellspacing="0" cellpadding="5" width="100%">
            <tr><th align="left">Ora</th><th align="left">Nome</th><th align="right">Coperti</th>\
            <th align="left">Tavolo</th><th align="left">Da sapere</th></tr>
            \(righe.joined(separator: "\n"))
            </table>
            <p><small>Contiene dati personali: a fine servizio va distrutto.</small></p>
            """)
    }

    static func allergeni(
        categorie: [MenuCategory], piatti: [MenuItem], locale: String, data: Date
    ) -> String {
        let sezioni = categorie.sorted { ($0.sort, $0.name) < ($1.sort, $1.name) }.compactMap { categoria -> String? in
            let suoi = piatti.filter { $0.categoryId == categoria.id }.sorted { ($0.sort, $0.name) < ($1.sort, $1.name) }
            guard !suoi.isEmpty else { return nil }
            let righe = suoi.map { piatto in
                let presenti = Allergen.allCases.filter(piatto.allergens.contains).map(\.label)
                return """
                <tr><td width="45%">\(testo(piatto.name))</td>\
                <td>\(presenti.isEmpty ? "nessuno indicato" : testo(presenti.joined(separator: ", ")))</td></tr>
                """
            }
            return """
            <h3>\(testo(categoria.name))</h3>
            <table border="1" cellspacing="0" cellpadding="5" width="100%">
            \(righe.joined(separator: "\n"))
            </table>
            """
        }
        return pagina(
            titolo: "Allergeni", locale: locale,
            corpo: """
            <p>Aggiornato al \(data.formatted(.dateTime.day().month(.wide).year().locale(lingua))). \
            I quattordici allergeni sono quelli dell'allegato II del regolamento UE 1169/2011: \
            \(testo(Allergen.allCases.map { $0.label.lowercased() }.joined(separator: ", "))).</p>
            \(sezioni.joined(separator: "\n"))
            <p><small>Per qualunque dubbio, prima di ordinare chiedi a chi serve.</small></p>
            """)
    }

    // MARK: - Pezzi

    /// Nomi e note li scrivono le persone: un «&lt;» non deve diventare un tag.
    static func testo(_ valore: String) -> String {
        valore.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func ora(_ istante: Date) -> String {
        istante.formatted(.dateTime.hour().minute().locale(lingua))
    }

    private static func etichette(_ riga: ServiceSheetRow) -> String {
        let voci = FoglioServizio.etichette(riga)
        return voci.isEmpty ? "" : "<br><small>\(testo(voci.joined(separator: ", ")))</small>"
    }

    private static func note(_ riga: ServiceSheetRow) -> String {
        var voci: [String] = []
        if let allergie = riga.allergies { voci.append("<b>ALLERGIE: \(testo(allergie))</b>") }
        voci += [riga.note, riga.profileNote].compactMap { $0 }.filter { !$0.isEmpty }.map(testo)
        return voci.joined(separator: "<br>")
    }

    private static func pagina(titolo: String, locale: String, corpo: String) -> String {
        """
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, Helvetica, sans-serif; font-size: 11pt; }
        table { border-collapse: collapse; }
        td, th { vertical-align: top; }
        </style></head><body>
        \(locale.isEmpty ? "" : "<p>\(testo(locale))</p>")
        <h2>\(testo(titolo))</h2>
        \(corpo)
        </body></html>
        """
    }
}

/// L'elenco degli allergeni pronto da stampare.
struct ElencoAllergeni {
    let categorie: [MenuCategory]
    let piatti: [MenuItem]
    let locale: String

    /// I piatti senza nemmeno un allergene scritto.
    var senzaIndicazioni: [MenuItem] { piatti.filter(\.allergens.isEmpty) }

    var avviso: String {
        let nomi = senzaIndicazioni.prefix(5).map(\.name).joined(separator: ", ")
        let altri = senzaIndicazioni.count - 5
        return altri > 0
            ? String(localized: "Senza allergeni indicati: \(nomi) e altri \(altri). Controlla che sia giusto prima di stampare.")
            : String(localized: "Senza allergeni indicati: \(nomi). Controlla che sia giusto prima di stampare.")
    }

    @MainActor
    func stampa() -> Bool {
        Stampa.foglio(
            Fogli.allergeni(categorie: categorie, piatti: piatti, locale: locale, data: Date()),
            nome: String(localized: "Allergeni"))
    }
}
