import Foundation
import Observation
import EMCoreDomain

/// Orari di servizio, durate e pagina di prenotazione, come stato da modificare.
///
/// Il database tiene una riga per giorno; chi gestisce il locale ragiona per
/// fasce («cena, dal martedì alla domenica»). Qui si passa dalle une alle altre.
@Observable
@MainActor
final class RegolePrenotazioniModel {
    struct Fascia: Identifiable, Equatable {
        let id = UUID()
        /// 1 = lunedì, 7 = domenica.
        var giorni: Set<Int>
        /// In minuti dalla mezzanotte.
        var prima: Int
        var ultima: Int
    }

    struct Durata: Identifiable, Equatable {
        let id = UUID()
        var daCoperti: Int
        var minuti: Int
    }

    var regole = BookingRules()
    var fasce: [Fascia] = []
    var durate: [Durata] = []
    private(set) var caricamento = false
    /// Solo con le regole lette si salva: altrimenti si scriverebbe il vuoto
    /// sopra gli orari veri.
    private(set) var caricate = false
    private(set) var salvataggio = false
    private(set) var salvate = false
    var avviso: String?

    private let data: any BookingRulesData

    init(data: any BookingRulesData) {
        self.data = data
    }

    /// Che cosa manca per salvare, detto a chi scrive.
    var problema: String? {
        if fasce.contains(where: { $0.giorni.isEmpty }) {
            return String(localized: "Scegli almeno un giorno per ogni fascia.")
        }
        if fasce.contains(where: { $0.ultima < $0.prima }) {
            return String(localized: "L'ultima prenotazione non può venire prima della prima.")
        }
        if Set(durate.map(\.daCoperti)).count != durate.count {
            return String(localized: "Ci sono due durate per lo stesso numero di coperti.")
        }
        guard regole.onlineEnabled else { return nil }
        if regole.venueName.trimmingCharacters(in: .whitespaces).isEmpty
            || regole.venuePhone.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(localized: "Per accendere la pagina servono il nome e il telefono del locale.")
        }
        if fasce.isEmpty {
            return String(localized: "Per accendere la pagina serve almeno una fascia di orari.")
        }
        return nil
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            regole = try await data.rules()
            fasce = Self.fasce(da: regole.hours)
            durate = regole.durations.map { Durata(daCoperti: $0.minCovers, minuti: $0.minutes) }
            avviso = nil
            caricate = true
        } catch {
            avviso = error.displayMessage
        }
    }

    func salva() async {
        guard caricate, !salvataggio, problema == nil else { return }
        salvataggio = true
        defer { salvataggio = false }
        var nuove = regole
        nuove.hours = fasce.flatMap { fascia in
            fascia.giorni.sorted().map {
                BookingRules.Service(weekday: $0, firstSeating: Self.ora(fascia.prima),
                                     lastSeating: Self.ora(fascia.ultima))
            }
        }
        nuove.durations = durate.map { BookingRules.Stay(minCovers: $0.daCoperti, minutes: $0.minuti) }
        do {
            try await data.save(nuove)
            avviso = nil
            salvate = true
        } catch {
            avviso = error.displayMessage
        }
    }

    // MARK: - Fasce, durate e chiusure

    func aggiungiFascia() {
        fasce.append(Fascia(giorni: Set(1...7), prima: 19 * 60 + 30, ultima: 21 * 60 + 30))
    }

    func aggiungiDurata() {
        let ultima = durate.max { $0.daCoperti < $1.daCoperti }
        durate.append(Durata(daCoperti: (ultima?.daCoperti ?? 0) + 2, minuti: ultima?.minuti ?? 120))
    }

    /// La durata per un coperto vale per chi non ne ha una sua: non si toglie.
    func togliDurate(_ indici: IndexSet) {
        let tolte = Set(indici.map { durate[$0].id })
        durate.removeAll { tolte.contains($0.id) && $0.daCoperti != 1 }
    }

    func aggiungiChiusura(_ giorno: Date) {
        let testo = Self.giorno(giorno)
        guard !regole.closedDays.contains(testo) else { return }
        regole.closedDays = (regole.closedDays + [testo]).sorted()
    }

    // MARK: - Fra il database e lo schermo

    /// Le righe con gli stessi orari diventano una fascia sola, in ordine di ora.
    static func fasce(da righe: [BookingRules.Service]) -> [Fascia] {
        Dictionary(grouping: righe) { [minuti($0.firstSeating), minuti($0.lastSeating)] }
            .map { Fascia(giorni: Set($1.map(\.weekday)), prima: $0[0], ultima: $0[1]) }
            .sorted { ($0.prima, $0.ultima) < ($1.prima, $1.ultima) }
    }

    static func minuti(_ ora: String) -> Int {
        let parti = ora.split(separator: ":").compactMap { Int($0) }
        return parti.count == 2 ? parti[0] * 60 + parti[1] : 0
    }

    static func ora(_ minuti: Int) -> String {
        let cifre = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
        return "\(cifre(minuti / 60)):\(cifre(minuti % 60))"
    }

    private static let formatoGiorno = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()

    static func giorno(_ data: Date) -> String { data.formatted(formatoGiorno) }
    static func data(_ giorno: String) -> Date? { try? Date(giorno, strategy: formatoGiorno) }
}
