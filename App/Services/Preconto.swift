import Foundation
import EMCoreDomain
import EMHardwareKit

/// Il foglio che si porta al tavolo quando il cliente chiede il conto.
///
/// Non è un documento fiscale e **lo dice sempre**, in testa e in fondo: la
/// scritta non è un'impostazione e non si può togliere. Un foglio con piatti,
/// prezzi e totale che non lo dicesse sarebbe facile da scambiare per uno
/// scontrino, dal cliente e da chi controlla.
enum Preconto {
    /// Quante battute stanno su una riga di una stampante da 80 mm.
    static let colonne = 42

    static func documento(
        _ bill: OrderBill, tavolo: String, locale: VenueSettings, ora: Date
    ) -> PrintDocument {
        let nome = locale.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let messaggio = locale.billFooter.trimmingCharacters(in: .whitespacesAndNewlines)
        let quando = ora.formatted(Date.VerbatimFormatStyle(
            format: "\(day: .twoDigits)/\(month: .twoDigits)/\(year: .defaultDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: TimeZone(identifier: "Europe/Rome") ?? .current,
            calendar: Calendar(identifier: .gregorian)))

        var righe: [PrintDocument.Line] = [
            .init(text: "PRECONTO", emphasis: .big),
            .init(text: "NON FISCALE", emphasis: .big),
            .init(text: "Tavolo \(tavolo)  \(quando)"),
            .init(text: String(repeating: "-", count: colonne)),
        ]
        righe += piatti(bill.lines)
        let coperto = bill.order.covers * bill.order.coverChargeCents
        if coperto > 0 {
            righe += voce("\(bill.order.covers) x Coperto", cents: coperto)
        }
        if bill.order.discountCents > 0 {
            righe += voce("Sconto", cents: -bill.order.discountCents)
        }
        righe += [
            .init(text: String(repeating: "-", count: colonne)),
            .init(text: "TOTALE \(ReportCSV.euro(totale(bill)))", emphasis: .big),
        ]
        if !messaggio.isEmpty {
            righe += [.init(text: ""), .init(text: messaggio)]
        }
        righe += [
            .init(text: ""),
            .init(text: "DOCUMENTO NON FISCALE"),
            .init(text: "Non vale come scontrino o ricevuta."),
        ]
        return PrintDocument(title: nome.isEmpty ? "CONTO" : nome, lines: righe)
    }

    /// Il dovuto come lo calcola il server: righe più coperto meno sconto.
    static func totale(_ bill: OrderBill) -> Int {
        bill.lines.reduce(0) { $0 + $1.unitPriceCents * $1.quantity }
            + bill.order.covers * bill.order.coverChargeCents - bill.order.discountCents
    }

    /// I piatti nell'ordine in cui sono arrivati, con sotto le varianti e le
    /// scelte dei menù composti. Le note no: parlano alla cucina.
    private static func piatti(_ lines: [OrderLine]) -> [PrintDocument.Line] {
        let scelte = Dictionary(grouping: lines.filter { $0.parentLineId != nil }) { $0.parentLineId }
        return lines.filter { $0.parentLineId == nil }
            .sorted { ($0.course, $0.createdAt, $0.itemName) < ($1.course, $1.createdAt, $1.itemName) }
            .flatMap { riga in
                piatto(riga, rientro: "") + (scelte[riga.id] ?? []).flatMap { piatto($0, rientro: "  ") }
            }
    }

    private static func piatto(_ riga: OrderLine, rientro: String) -> [PrintDocument.Line] {
        let testo = "\(rientro)\(riga.quantity) x \(riga.itemName)"
        let importo = riga.unitPriceCents * riga.quantity
        // La scelta di un menù composto senza supplemento è già nel prezzo del
        // menù: uno «0,00» accanto farebbe solo domande.
        let prima = importo == 0 && !rientro.isEmpty
            ? [PrintDocument.Line(text: testo)] : voce(testo, cents: importo)
        return prima + riga.variants.map { .init(text: "\(rientro)    \($0.name)", emphasis: .small) }
    }

    /// Descrizione a sinistra, importo allineato a destra. Un nome troppo lungo
    /// prende una riga sua invece di essere tagliato.
    static func voce(_ testo: String, cents: Int) -> [PrintDocument.Line] {
        let importo = ReportCSV.euro(cents)
        let spazio = colonne - testo.count - importo.count
        if spazio >= 1 {
            return [.init(text: testo + String(repeating: " ", count: spazio) + importo)]
        }
        return [
            .init(text: testo),
            .init(text: String(repeating: " ", count: max(0, colonne - importo.count)) + importo),
        ]
    }
}
