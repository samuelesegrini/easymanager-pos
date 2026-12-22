import EMCoreDomain
import EMHardwareKit
import EMOrderTaking
import EMOrderTakingHardware

/// La carta che un reparto deve ricevere fuori dal normale invio: lo storno di
/// un piatto, un tavolo spostato, una comanda rimasta in coda senza rete.
struct CartaReparto: Sendable {
    /// Stampa e restituisce i reparti rimasti senza carta.
    ///
    /// Un reparto senza stampante configurata non è un guasto: lavora sullo
    /// schermo della cucina, che si aggiorna da solo.
    let stampa: @Sendable ([OrderPrintTicket]) async -> [String]

    static func live(devices: any HardwareAdminData) -> CartaReparto {
        CartaReparto { tickets in
            guard !tickets.isEmpty else { return [] }
            guard let rows = try? await devices.active() else {
                return tickets.map(\.department)
            }
            let conStampante = Set(rows.filter { $0.kind == "receipt_printer" }.compactMap(\.department))
            let printer = HardwareOrderPrinter(hub: await HardwareComposer.buildRegistry(from: rows))
            var mancati: [String] = []
            for ticket in tickets where conStampante.contains(ticket.department) {
                do {
                    try await printer.print(ticket)
                } catch {
                    mancati.append(ticket.department)
                }
            }
            return mancati
        }
    }
}
