import Foundation
import Observation
import EMCoreDomain

/// La giornata del titolare, come stato che si può guidare.
///
/// Sostituisce l'«Incasso di oggi», che era un numero solo: qui venduto e
/// incassato stanno separati (migrazione `00030`), con il confronto con lo
/// stesso giorno della settimana prima e il resto della serata sotto.
@Observable
@MainActor
final class ReportModel {
    /// La giornata guardata; `nil` è quella in corso, che decide il database.
    private(set) var giorno: Date?
    private(set) var report: DayReport?
    private(set) var caricamento = false
    var errore: AdminDataFailure?
    /// La giornata fiscale in corso, come l'ha detta il database l'ultima volta.
    private var giornataInCorso: Date?

    private let data: any ReportData
    private let adesso: @Sendable () -> Date

    init(data: any ReportData, report: DayReport? = nil,
         adesso: @escaping @Sendable () -> Date = { Date() }) {
        self.data = data
        self.report = report
        self.adesso = adesso
    }

    /// Si guarda la giornata in corso: non c'è un «domani» da aprire.
    var eOggi: Bool { giorno == nil }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            let letto = try await data.day(giorno)
            report = letto
            if giorno == nil { giornataInCorso = letto.day }
            errore = nil
        } catch {
            // Si tiene il report di prima invece di svuotare la schermata: un
            // errore di rete a fine serata non deve far sparire i numeri.
            errore = error
        }
    }

    /// Un giorno indietro (`-1`) o avanti (`1`), e lo si carica.
    ///
    /// Arrivati alla giornata in corso si torna a `nil`: quale sia «oggi» lo
    /// decide il database, che sa a che ora finisce la notte fiscale, e non
    /// l'orologio del dispositivo.
    func sposta(giorni: Int) async {
        let base = giorno ?? giornataInCorso ?? adesso()
        let nuovo = Self.calendario.date(byAdding: .day, value: giorni, to: base) ?? base
        let oggi = giornataInCorso ?? adesso()
        giorno = Self.calendario.compare(nuovo, to: oggi, toGranularity: .day) == .orderedAscending
            ? nuovo : nil
        await carica()
    }

    /// La variazione rispetto alla settimana prima, in proporzione (0,12 = +12%).
    /// `nil` se il confronto non c'è o se la settimana prima era zero.
    nonisolated static func variazione(_ oggi: Int, _ prima: Int?) -> Double? {
        guard let prima, prima != 0 else { return nil }
        return Double(oggi - prima) / Double(prima)
    }

    /// Il CSV della giornata mostrata.
    var csv: FileCSV? {
        report.map { FileCSV(nome: ReportCSV.nomeFile(giornata: $0.day), testo: ReportCSV.giornata($0)) }
    }

    /// Il calendario di Roma: «ieri» si conta nel fuso della giornata fiscale.
    nonisolated static var calendario: Calendar {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = TimeZone(identifier: "Europe/Rome") ?? .gmt
        return calendario
    }
}

/// Il registro dei corrispettivi di un periodo, da guardare ed esportare.
@Observable
@MainActor
final class PeriodoReportModel {
    var dal: Date
    var al: Date
    private(set) var giorni: [PeriodDay] = []
    private(set) var caricamento = false
    var errore: AdminDataFailure?

    private let data: any ReportData

    /// Parte dal mese in corso: è la domanda del commercialista.
    init(data: any ReportData, adesso: Date = Date()) {
        self.data = data
        let calendario = ReportModel.calendario
        let inizio = calendario.dateInterval(of: .month, for: adesso)?.start ?? adesso
        dal = inizio
        al = adesso
    }

    /// Un anno al massimo, e mai al contrario: lo rifiuterebbe il database,
    /// e qui si dice prima di chiedere.
    var periodoValido: Bool {
        guard dal <= al else { return false }
        let giorni = ReportModel.calendario.dateComponents([.day], from: dal, to: al).day ?? 0
        return giorni <= 366
    }

    var totaleVenduto: Int { giorni.reduce(0) { $0 + $1.soldCents } }
    var totaleIncassato: Int { giorni.reduce(0) { $0 + $1.collectedCents } }

    func carica() async {
        guard periodoValido else { return }
        caricamento = true
        defer { caricamento = false }
        do {
            giorni = try await data.period(from: dal, through: al)
            errore = nil
        } catch {
            errore = error
        }
    }

    var csv: FileCSV {
        FileCSV(nome: ReportCSV.nomeFile(dal: dal, al: al), testo: ReportCSV.periodo(giorni))
    }
}
