import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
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
    let register: any RegisterData
    let devices: any HardwareAdminData
    let checkout: CheckoutStores
    let primaNota: any PrimaNotaData
    let customerId: UUID
    let staff: Staff

    @State private var ordini: [Order] = []
    @State private var caricamento = false

    var body: some View {
        List(ordini) { ordine in
            NavigationLink {
                CassaView(checkout: checkout, devices: devices, orderID: ordine.id,
                          staff: staff, primaNota: primaNota)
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
        ordini = (try? await register.suspendedOrders(customerID: customerId)) ?? []
    }
}
