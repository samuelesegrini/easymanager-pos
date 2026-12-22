import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Il CSV per il commercialista e la giornata che si sfoglia, senza montare la view.
@Suite("Report del titolare")
struct ReportTests {
    private static func giorno(_ testo: String) -> Date {
        // Mezzogiorno di Roma: nessun fuso lo porta al giorno prima o dopo.
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "Europe/Rome")!
        let parti = testo.split(separator: "-").compactMap { Int($0) }
        return calendario.date(from: DateComponents(year: parti[0], month: parti[1],
                                                    day: parti[2], hour: 12))!
    }

    @Test("Gli importi sono numeri con la virgola, senza migliaia e senza simbolo")
    func importi() {
        #expect(ReportCSV.euro(0) == "0,00")
        #expect(ReportCSV.euro(5) == "0,05")
        #expect(ReportCSV.euro(123_456) == "1234,56")
        #expect(ReportCSV.euro(-150) == "-1,50")
    }

    @Test("Un campo va tra virgolette solo se contiene il separatore, virgolette o un a capo")
    func campi() {
        #expect(ReportCSV.campo("Caffè") == "Caffè")
        #expect(ReportCSV.campo("Pasta; fagioli") == "\"Pasta; fagioli\"")
        #expect(ReportCSV.campo("Il \"solito\"") == "\"Il \"\"solito\"\"\"")
    }

    @Test("La data è gg/mm/aaaa nel giorno fiscale")
    func date() {
        #expect(ReportCSV.data(Self.giorno("2026-03-08")) == "08/03/2026")
    }

    @Test("Il periodo ha intestazione, una riga per giornata e il totale")
    func periodo() {
        let giorni = [
            PeriodDay(day: Self.giorno("2026-03-07"), soldCents: 10_000, collectedCents: 9_000,
                      bills: 3, covers: 7, refundsCents: 0,
                      byMethod: [MethodTotal(method: .contanti, totalCents: 9_000, movements: 3)]),
            PeriodDay(day: Self.giorno("2026-03-08"), soldCents: 5_050, collectedCents: 6_000,
                      bills: 2, covers: 4, refundsCents: 500,
                      byMethod: [MethodTotal(method: .pos, totalCents: 4_000, movements: 1),
                                 MethodTotal(method: .buonoPasto, totalCents: 2_500, movements: 5)]),
        ]
        let csv = ReportCSV.periodo(giorni)
        #expect(csv.hasPrefix("\u{FEFF}"), "senza BOM Excel legge male le lettere accentate")
        let righe = csv.dropFirst().split(separator: "\r\n").map(String.init)
        #expect(righe.count == 4)
        #expect(righe[0] == "Giornata;Venduto;Incassato;Contanti;POS;Buoni pasto;Altro;Resi;Conti;Coperti")
        #expect(righe[2] == "08/03/2026;50,50;60,00;0,00;40,00;25,00;0,00;5,00;2;4")
        #expect(righe[3] == "Totale;150,50;150,00;90,00;40,00;25,00;0,00;5,00;5;11")
    }

    @Test("La giornata porta il riepilogo e il cameriere senza nome come banco")
    func giornata() {
        let csv = ReportCSV.giornata(.preview(day: Self.giorno("2026-03-08")))
        #expect(csv.contains("Giornata;08/03/2026\r\n"))
        #expect(csv.contains("Venduto;2843,50\r\n"))
        #expect(csv.contains("Buoni pasto;161,00;23\r\n"))
        #expect(csv.contains("Banco e portali;9;13;405,00\r\n"))
        #expect(csv.contains("21:00;841,50;8\r\n"))
        // 1140 secondi sono 19 minuti; 780 sono 13.
        #expect(csv.contains("cucina;96;19,0;13,0;41,0\r\n"))
    }

    @Test("La variazione si calcola solo se c'è con cosa confrontare")
    func variazione() {
        #expect(ReportModel.variazione(112, 100) == 0.12)
        #expect(ReportModel.variazione(100, nil) == nil)
        #expect(ReportModel.variazione(100, 0) == nil)
    }

    @Test("Un errore tiene i numeri di prima invece di svuotare la schermata")
    @MainActor
    func erroreTieneIlReport() async {
        let model = ReportModel(data: PreviewReportData(failure: .unavailable(nil)),
                                report: .preview())
        await model.carica()
        #expect(model.report != nil)
        #expect(model.errore == .unavailable(nil))
    }

    @Test("Si sfoglia indietro, e tornando avanti si ritorna alla giornata in corso")
    @MainActor
    func sfoglia() async {
        let oggi = Self.giorno("2026-03-08")
        let dati = GiornateRegistrate(oggi: oggi)
        let model = ReportModel(data: dati, adesso: { oggi })
        await model.carica()
        #expect(model.eOggi)
        await model.sposta(giorni: -1)
        #expect(!model.eOggi)
        #expect(model.report.map { Reports.dayString($0.day) } == "2026-03-07")
        await model.sposta(giorni: 1)
        #expect(model.eOggi)
        #expect(await dati.richieste == [nil, "2026-03-07", nil])
    }

    @Test("Il periodo parte dal primo del mese e rifiuta più di un anno")
    @MainActor
    func periodoValido() {
        let model = PeriodoReportModel(data: PreviewReportData(), adesso: Self.giorno("2026-03-18"))
        #expect(Reports.dayString(model.dal) == "2026-03-01")
        #expect(model.periodoValido)
        model.dal = Self.giorno("2025-01-01")
        #expect(!model.periodoValido)
        model.dal = Self.giorno("2026-03-19")
        #expect(!model.periodoValido)
    }
}

/// Risponde con la giornata chiesta e ricorda le richieste.
private actor GiornateRegistrate: ReportData {
    let oggi: Date
    private(set) var richieste: [String?] = []

    init(oggi: Date) { self.oggi = oggi }

    func day(_ day: Date?) async throws(AdminDataFailure) -> DayReport {
        richieste.append(day.map(Reports.dayString))
        return DayReport(day: day ?? oggi, soldCents: 0, collectedCents: 0, bills: 0,
                         covers: 0, averageBillCents: nil)
    }

    func period(from: Date, through: Date) async throws(AdminDataFailure) -> [PeriodDay] { [] }

    func vat(from: Date, through: Date) async throws(AdminDataFailure) -> [VATDay] { [] }
}
