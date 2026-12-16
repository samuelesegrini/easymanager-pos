import Foundation
import Observation
import EMCoreDomain
import EMCheckout
import EMHardwareKit

/// I conti aperti e gli slot di banco, come stato che si può guidare.
@Observable
@MainActor
final class ContiModel {
    private(set) var tavoli: [TableStatus] = []
    private(set) var fiscal: (any CheckoutFiscalIssuing)?
    private(set) var terminal: (any CheckoutPaymentAuthorizing)?
    private(set) var caricamento = false
    var avviso: String?

    private let floor: any FloorAdminData
    private let devices: any HardwareAdminData
    private let register: any RegisterData
    private let registro: (@MainActor ([DeviceConfiguration]) async -> HardwareHub)

    init(
        floor: any FloorAdminData,
        devices: any HardwareAdminData,
        register: any RegisterData,
        registro: @escaping @MainActor ([DeviceConfiguration]) async -> HardwareHub
            = { await HardwareComposer.buildRegistry(from: $0) }
    ) {
        self.floor = floor
        self.devices = devices
        self.register = register
        self.registro = registro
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
        if let rows = try? await devices.active() {
            let porte = await CheckoutHardware.from(await registro(rows))
            fiscal = porte.fiscal
            terminal = porte.terminal
        }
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
