import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

/// Il registro delle azioni sensibili, come stato che si può guidare.
///
/// Risponde alla domanda che ogni titolare fa prima o poi: *cosa è successo di
/// strano ieri sera?* Annullamenti, sconti, resi, prezzi liberi, cambi di
/// listino, riscatti di punti; e, se li si vuole, gli accessi.
@Observable
@MainActor
final class RegistroModel {
    /// La giornata guardata, nel calendario di Roma.
    var giorno: Date
    /// Mostra anche entrate, uscite e PIN sbagliati: utili per ricostruire,
    /// rumorosi per leggere.
    var mostraAccessi = false
    private(set) var voci: [ActionLogEntry] = []
    private(set) var caricamento = false
    var errore: AdminDataFailure?

    private let data: any ActionLogData

    init(data: any ActionLogData, giorno: Date = Date()) {
        self.data = data
        self.giorno = giorno
    }

    static let accessi: Set<ActionKind> = [.turnoAperto, .turnoChiuso, .pinErrato]

    var visibili: [ActionLogEntry] {
        mostraAccessi ? voci : voci.filter { !Self.accessi.contains($0.action) }
    }

    /// I PIN sbagliati della giornata: tanti in fila sono qualcuno che prova.
    var pinErrati: Int { voci.count { $0.action == .pinErrato } }

    func carica() async {
        let (da, a) = Self.intervallo(giorno)
        caricamento = true
        defer { caricamento = false }
        do {
            voci = try await data.entries(from: da, to: a)
            errore = nil
        } catch {
            errore = error
        }
    }

    /// Da mezzanotte a mezzanotte, a Roma.
    nonisolated static func intervallo(_ giorno: Date) -> (Date, Date) {
        let calendario = ReportModel.calendario
        let inizio = calendario.startOfDay(for: giorno)
        let fine = calendario.date(byAdding: .day, value: 1, to: inizio) ?? inizio
        return (inizio, fine)
    }

    nonisolated static func titolo(_ azione: ActionKind) -> String {
        switch azione {
        case .turnoAperto: String(localized: "Entrata in turno")
        case .turnoChiuso: String(localized: "Fine turno")
        case .pinErrato: String(localized: "PIN sbagliato")
        case .annullamento: String(localized: "Conto annullato")
        case .sconto: String(localized: "Sconto")
        case .reso: String(localized: "Reso")
        case .prezzoLibero: String(localized: "Prezzo libero")
        case .cambioListino: String(localized: "Cambio listino")
        case .riscattoPunti: String(localized: "Punti riscattati")
        case .sospeso: String(localized: "Conto in sospeso")
        case .storno: String(localized: "Riga stornata")
        case .spostamento: String(localized: "Tavolo spostato")
        case .unione: String(localized: "Conti uniti")
        case .posIncerto: String(localized: "Carta con esito incerto")
        case .posVerificato: String(localized: "Carta verificata")
        case .preconto: String(localized: "Preconto")
        case .cassetto: String(localized: "Cassetto aperto")
        case .cassaAperta: String(localized: "Cassa aperta")
        case .movimentoCassa: String(localized: "Movimento di cassa")
        case .cassaChiusa: String(localized: "Cassa chiusa")
        case .emergenzaFiscale: String(localized: "Vendita senza scontrino")
        case .regolarizzazione: String(localized: "Vendita regolarizzata")
        case .clienteEsportato: String(localized: "Dati di un cliente esportati")
        case .clienteCancellato: String(localized: "Cliente cancellato")
        case .chiusuraFiscale: String(localized: "Giornata fiscale chiusa")
        }
    }

    nonisolated static func simbolo(_ azione: ActionKind) -> String {
        switch azione {
        case .turnoAperto: "person.badge.key"
        case .turnoChiuso: "lock"
        case .pinErrato: "exclamationmark.lock"
        case .annullamento: "xmark.circle"
        case .sconto: "percent"
        case .reso: "arrow.uturn.left"
        case .prezzoLibero: "pencil.and.list.clipboard"
        case .cambioListino: "list.bullet.rectangle"
        case .riscattoPunti: "star.circle"
        case .sospeso: "clock.badge.exclamationmark"
        case .storno: "minus.circle"
        case .spostamento: "arrow.left.arrow.right"
        case .unione: "arrow.triangle.merge"
        case .posIncerto: "creditcard.trianglebadge.exclamationmark"
        case .posVerificato: "creditcard.and.123"
        case .preconto: "printer"
        case .cassetto: "tray.and.arrow.up"
        case .cassaAperta: "sunrise"
        case .movimentoCassa: "banknote"
        case .cassaChiusa: "checkmark.seal"
        case .emergenzaFiscale: "exclamationmark.arrow.circlepath"
        case .regolarizzazione: "doc.badge.checkmark"
        case .clienteEsportato: "person.crop.circle.badge.checkmark"
        case .clienteCancellato: "person.crop.circle.badge.xmark"
        case .chiusuraFiscale: "lock.doc"
        }
    }

    /// Quanto pesa a colpo d'occhio: un annullamento o un PIN sbagliato si
    /// guardano prima di un'entrata in turno.
    nonisolated static func ruolo(_ azione: ActionKind) -> EMStatusRole {
        switch azione {
        case .annullamento, .pinErrato, .storno, .posIncerto, .emergenzaFiscale: .urgenza
        case .sconto, .reso, .prezzoLibero, .cambioListino, .sospeso, .cassetto, .movimentoCassa,
             .clienteCancellato: .attesa
        case .riscattoPunti, .spostamento, .unione, .posVerificato, .preconto, .cassaAperta, .cassaChiusa,
             .regolarizzazione, .clienteEsportato, .chiusuraFiscale: .corso
        case .turnoAperto, .turnoChiuso: .neutro
        }
    }
}
