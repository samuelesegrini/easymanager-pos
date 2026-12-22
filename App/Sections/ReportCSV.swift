import Foundation
import EMCoreDomain

/// Il report in CSV, per il foglio di calcolo del titolare e per il
/// commercialista.
///
/// Il formato è quello che Excel e Numbers aprono senza domande con le
/// impostazioni italiane: punto e virgola come separatore, virgola decimale,
/// date `gg/mm/aaaa`, e il BOM UTF-8 in testa — senza, Excel su Windows legge
/// «Caffè» come «CaffÃ¨». Gli importi sono numeri, non testo con il simbolo
/// dell'euro, così si sommano.
enum ReportCSV {
    static let separatore = ";"
    private static let bom = "\u{FEFF}"

    // MARK: - Il periodo

    /// Il registro dei corrispettivi: una riga per giornata, e il totale.
    static func periodo(_ giorni: [PeriodDay]) -> String {
        var righe = [[
            "Giornata", "Venduto", "Incassato", "Contanti", "POS", "Buoni pasto",
            "Altro", "Resi", "Conti", "Coperti",
        ]]
        for giorno in giorni {
            righe.append([
                data(giorno.day), euro(giorno.soldCents), euro(giorno.collectedCents),
                euro(giorno.collected(by: .contanti)), euro(giorno.collected(by: .pos)),
                euro(giorno.collected(by: .buonoPasto)), euro(giorno.collected(by: .altro)),
                euro(giorno.refundsCents), "\(giorno.bills)", "\(giorno.covers)",
            ])
        }
        func somma(_ valore: (PeriodDay) -> Int) -> Int { giorni.reduce(0) { $0 + valore($1) } }
        righe.append([
            "Totale", euro(somma(\.soldCents)), euro(somma(\.collectedCents)),
            euro(somma { $0.collected(by: .contanti) }), euro(somma { $0.collected(by: .pos) }),
            euro(somma { $0.collected(by: .buonoPasto) }), euro(somma { $0.collected(by: .altro) }),
            euro(somma(\.refundsCents)), "\(somma(\.bills))", "\(somma(\.covers))",
        ])
        return testo(righe)
    }

    /// I corrispettivi per giornata e aliquota, con i totali del periodo.
    static func aliquote(_ righeIVA: [VATDay], totali: [VATDay]) -> String {
        func riga(_ titolo: String, _ voce: VATDay) -> [String] {
            [
                titolo, voce.rate.map(aliquota) ?? "Non nota",
                euro(voce.salesCents), euro(voce.emergencyCents), euro(voce.refundsCents),
                euro(voce.netCents), voce.taxableCents.map(euro) ?? "", voce.vatCents.map(euro) ?? "",
                euro(voce.toRegularizeCents),
            ]
        }
        return testo([[
            "Giornata", "Aliquota %", "Scontrini", "Senza scontrino", "Resi", "Netto",
            "Imponibile", "IVA", "Da regolarizzare",
        ]] + righeIVA.map { riga(data($0.day), $0) } + totali.map { riga("Totale", $0) })
    }

    /// `10`, `22`, `5,5`: un numero che il foglio di calcolo sa leggere.
    static func aliquota(_ valore: Double) -> String {
        valore.formatted(.number.grouping(.never).locale(Locale(identifier: "it_IT")))
    }

    // MARK: - La giornata

    /// La giornata per sezioni, separate da una riga vuota: riepilogo, metodi,
    /// ore, piatti, camerieri, tempi.
    static func giornata(_ report: DayReport) -> String {
        var righe: [[String]] = [
            ["Giornata", data(report.day)],
            ["Venduto", euro(report.soldCents)],
            ["Incassato", euro(report.collectedCents)],
            ["Conti", "\(report.bills)"],
            ["Coperti", "\(report.covers)"],
            ["Scontrino medio", report.averageBillCents.map(euro) ?? ""],
            ["Sconti", euro(report.discountsCents)],
            ["Mance", euro(report.tipsCents)],
            ["Resi", euro(report.refundsCents)],
        ]
        if let prima = report.previousWeek {
            righe.append(["Venduto \(data(prima.day))", euro(prima.soldCents)])
        }
        righe += [[], ["Metodo", "Incassato", "Movimenti"]]
        righe += report.byMethod.map { [nome($0.method), euro($0.totalCents), "\($0.movements)"] }
        righe += [[], ["Ora", "Venduto", "Conti"]]
        righe += report.byHour.map { [String(format: "%02d:00", $0.hour), euro($0.soldCents), "\($0.bills)"] }
        righe += [[], ["Piatto", "Pezzi", "Venduto"]]
        righe += report.topItems.map { [$0.name, "\($0.pieces)", euro($0.soldCents)] }
        righe += [[], ["Cameriere", "Conti", "Coperti", "Venduto"]]
        righe += report.waiters.map {
            [$0.name ?? String(localized: "Banco e portali"), "\($0.bills)", "\($0.covers)", euro($0.soldCents)]
        }
        righe += [[], ["Reparto", "Righe", "Attesa media (min)", "Preparazione media (min)", "Attesa massima (min)"]]
        righe += report.prepTimes.map {
            [$0.department, "\($0.lines)", minuti($0.waitSeconds), minuti($0.prepSeconds), minuti($0.maxWaitSeconds)]
        }
        return testo(righe)
    }

    /// Il nome del file, con la data: chi ne scarica tre in fila li distingue.
    static func nomeFile(giornata: Date) -> String {
        "report-\(Reports.dayString(giornata)).csv"
    }

    static func nomeFile(dal: Date, al: Date) -> String {
        "corrispettivi-\(Reports.dayString(dal))-\(Reports.dayString(al)).csv"
    }

    static func nomeFile(aliquoteDal dal: Date, al: Date) -> String {
        "aliquote-\(Reports.dayString(dal))-\(Reports.dayString(al)).csv"
    }

    // MARK: - Mattoni

    /// I centesimi come numero con la virgola, senza separatore delle migliaia:
    /// un punto in mezzo a un numero, per Excel in italiano, è testo.
    static func euro(_ cents: Int) -> String {
        let segno = cents < 0 ? "-" : ""
        let assoluto = cents.magnitude
        return "\(segno)\(assoluto / 100),\(String(format: "%02d", Int(assoluto % 100)))"
    }

    /// La giornata fiscale `gg/mm/aaaa`, nel fuso del locale.
    static func data(_ giorno: Date) -> String {
        // La giornata arriva dal database come stringa `aaaa-mm-gg`: si gira
        // quella, invece di passare da un calendario che potrebbe non essere
        // gregoriano o non essere di Roma.
        let parti = Reports.dayString(giorno).split(separator: "-")
        guard parti.count == 3 else { return Reports.dayString(giorno) }
        return "\(parti[2])/\(parti[1])/\(parti[0])"
    }

    static func nome(_ metodo: PaymentMethodDB) -> String {
        switch metodo {
        case .contanti: String(localized: "Contanti")
        case .pos: String(localized: "POS")
        case .buonoPasto: String(localized: "Buoni pasto")
        case .altro: String(localized: "Altro")
        }
    }

    private static func minuti(_ secondi: Int?) -> String {
        guard let secondi else { return "" }
        let decimi = (secondi * 10 + 30) / 60
        return "\(decimi / 10),\(decimi % 10)"
    }

    /// Un campo tra virgolette solo se serve: separatore, virgolette o a capo.
    static func campo(_ valore: String) -> String {
        guard valore.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) else {
            return valore
        }
        return "\"\(valore.replacing("\"", with: "\"\""))\""
    }

    private static func testo(_ righe: [[String]]) -> String {
        bom + righe.map { $0.map(campo).joined(separator: separatore) }.joined(separator: "\r\n") + "\r\n"
    }
}
