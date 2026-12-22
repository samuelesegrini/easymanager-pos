import Foundation
import Observation
import EMCoreDomain

/// I conti aperti e gli slot di banco, come stato che si può guidare.
@Observable
@MainActor
final class ContiModel {
    private(set) var tavoli: [TableStatus] = []
    private(set) var caricamento = false
    var avviso: String?

    private let floor: any FloorAdminData
    private let register: any RegisterData

    init(floor: any FloorAdminData, register: any RegisterData) {
        self.floor = floor
        self.register = register
    }

    /// I tavoli di sala con un conto aperto.
    var occupati: [TableStatus] { tavoli.filter { $0.occupied && !$0.isCounter } }
    /// I conti parcheggiati su uno slot di banco.
    var parcheggiati: [TableStatus] { tavoli.filter { $0.occupied && $0.isCounter } }
    /// Gli slot di banco liberi.
    var slotLiberi: [TableStatus] { tavoli.filter { !$0.occupied && $0.isCounter } }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        if let s = try? await floor.openTables() { tavoli = s }
    }

    /// Annulla un conto parcheggiato. Se ha già degli incassi il server rifiuta:
    /// lo si dice invece di nascondere il bottone, perché la strada giusta — il
    /// reso — è un'altra e va nominata.
    func svuota(_ slot: TableStatus) async {
        guard let orderId = slot.orderId else { return }
        do {
            try await register.cancelOrder(orderId)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: """
                Il conto \(slot.name) ha già degli incassi: si chiude con un reso, \
                non svuotandolo.
                """)
        }
    }
}
