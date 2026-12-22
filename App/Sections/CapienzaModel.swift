import Foundation
import Observation

/// La capienza delle prenotazioni come stato da modificare: quanti coperti si
/// possono prenotare nello stesso momento.
///
/// Prima della 0.3 si poteva prenotare un tavolo per ogni posto della sala e
/// poi qualcuno in più: il server controllava solo il tavolo, non il totale.
@Observable
@MainActor
final class CapienzaModel {
    /// Se c'è un limite.
    var limitata = false
    var coperti = 80
    private(set) var caricamento = false
    private(set) var salvataggio = false
    var avviso: String?
    private(set) var salvata = false

    private let data: any ReservationCapacityData

    init(data: any ReservationCapacityData) {
        self.data = data
    }

    /// Un limite sotto il coperto singolo non ha senso: il server lo rifiuta.
    var valida: Bool { !limitata || coperti > 0 }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            let attuale = try await data.capacity()
            limitata = attuale != nil
            if let attuale { coperti = attuale }
            avviso = nil
        } catch {
            avviso = error.displayMessage
        }
    }

    func salva() async {
        guard valida else { return }
        salvataggio = true
        defer { salvataggio = false }
        do {
            try await data.setCapacity(limitata ? coperti : nil)
            avviso = nil
            salvata = true
        } catch {
            avviso = error.displayMessage
        }
    }
}
