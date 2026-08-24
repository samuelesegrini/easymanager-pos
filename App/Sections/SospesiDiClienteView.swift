import SwiftUI
import EMCore
import EMCoreDomain
import EMLoyalty
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMCheckout

/// I conti che un cliente ha lasciato in sospeso: uno per riga, un tap per
/// saldarlo.
///
/// Vive nell'app e non in `EMLoyalty` perché tiene insieme due pacchetti che non
/// si importano fra loro (spec §4): i clienti da una parte, il checkout
/// dall'altra. L'app è l'unico compositore.
///
/// Il checkout che si apre **non batte un secondo scontrino**: quello è già
/// uscito il giorno del pasto, con l'importo non riscosso.
struct SospesiDiClienteView: View {
    let loyalty: any LoyaltyData
    let devices: any HardwareAdminData
    let checkout: CheckoutStores
    let customerId: UUID
    let staff: Staff

    @State private var ordini: [Order] = []
    @State private var fiscal: (any FiscalDevice)?
    @State private var terminal: (any PaymentDevice)?
    @State private var caricamento = false

    var body: some View {
        List(ordini) { ordine in
            NavigationLink {
                if let fiscal {
                    CheckoutView(model: checkout.model(
                        orderID: ordine.id,
                        staffID: staff.id,
                        fiscal: fiscal,
                        terminal: terminal
                    ))
                } else {
                    ContentUnavailableView("Registratore fiscale non configurato",
                        systemImage: "printer.dotmatrix",
                        description: Text("Serve una RT anche per incassare un sospeso: l'incasso va registrato."))
                }
            } label: {
                LabeledContent {
                    if let chiuso = ordine.closedAt {
                        Text(chiuso, format: .dateTime.day().month().year())
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    HStack(spacing: 8) {
                        EMStatusBadge(EMStatus(role: .attesa, symbol: "clock.arrow.circlepath",
                                               label: String(localized: "Sospeso")),
                                      size: .compatto)
                        Text("Conto del \(ordine.openedAt, format: .dateTime.day().month())")
                    }
                }
            }
            .emTapTarget(.riga, allargaInLarghezza: true)
        }
        .overlay {
            if ordini.isEmpty && !caricamento {
                ContentUnavailableView("Nessun conto in sospeso",
                                       systemImage: "checkmark.seal")
            }
        }
        .navigationTitle("Da saldare")
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true
        defer { caricamento = false }
        ordini = (try? await loyalty
            .suspendedOrders(customerID: customerId)) ?? []
        if let rows = try? await devices.active() {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            fiscal = try? await registry.fiscal()
            terminal = try? await registry.payment()
        }
    }
}
