import SwiftUI
import EMCheckout
import EMCheckoutUI
import EMCoreDomain
import EMDesignSystem

/// Il conto da incassare, uguale da ogni strada: dai Conti, dal banco, da un
/// sospeso e dal tavolo.
///
/// Senza registratore si incassa lo stesso e la vendita resta da regolarizzare;
/// senza POS configurato l'incasso con carta si registra a mano. Se però
/// l'elenco dei dispositivi non si legge non si finge un locale senza
/// registratore: si dice e si riprova, o il conto si chiuderebbe da
/// regolarizzare con la RT accesa.
struct CassaView: View {
    let checkout: CheckoutStores
    let devices: any HardwareAdminData
    let orderID: UUID
    let staff: Staff
    /// `nil` dove il cassetto non si offre: in sala il cassetto non c'è, e il
    /// database non accetterebbe la riga che dice chi l'ha aperto.
    let primaNota: (any PrimaNotaData)?
    /// Il titolo della schermata; `nil` per «Cassa».
    var titolo: String?

    @State private var hardware: CheckoutHardware?
    @State private var attesa = AttesaPagamento()
    @State private var errore: String?
    @State private var tentativo = 0

    var body: some View {
        Group {
            if let hardware {
                CheckoutView(
                    model: checkout.model(
                        orderID: orderID,
                        staffID: staff.id,
                        fiscal: hardware.fiscal ?? RegistratoreAssente(),
                        terminals: hardware.terminals,
                        configuration: hardware.configurazione
                    ),
                    openCashDrawer: apriCassetto(hardware),
                    title: titolo
                )
            } else if let errore {
                ContentUnavailableView {
                    Label("Dispositivi non letti", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errore)
                } actions: {
                    Button("Riprova") { tentativo += 1 }
                }
            } else {
                ProgressView()
            }
        }
        .sheet(item: $attesa.richiesta) { richiesta in
            AttesaPagamentoView(richiesta: richiesta, attesa: attesa)
        }
        .task(id: tentativo) {
            guard hardware == nil else { return }
            errore = nil
            do {
                let rows = try await devices.active()
                hardware = await .from(HardwareComposer.build(
                    from: rows,
                    online: devices.online.map { .init(servizio: $0, attesa: attesa) }
                ))
            } catch {
                errore = error.messaggioPerOperatore
            }
        }
    }

    private func apriCassetto(_ hardware: CheckoutHardware) -> (() async throws -> Void)? {
        guard let primaNota, let cassetto = hardware.cassetto else { return nil }
        return {
            // Prima la riga e poi l'impulso: un cassetto aperto senza traccia è
            // proprio quello che a fine serata non si saprebbe spiegare.
            try await primaNota.annotaCassetto(motivo: String(localized: "Dal conto"))
            try await cassetto()
        }
    }
}
