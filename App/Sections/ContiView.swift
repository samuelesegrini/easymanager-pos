import SwiftUI
import EMCore
import EMHardwareKit
import EMCheckout

/// La lista dei tavoli occupati per la cassa: un tap apre il conto da chiudere.
/// Registratore fiscale e POS si risolvono dai dispositivi della postazione (la
/// RT batte lo scontrino; il POS, se configurato, incassa senza ridigitare).
struct ContiView: View {
    let client: SupabaseClient
    let staff: Staff

    @State private var tables: [TableStatus] = []
    @State private var fiscal: (any FiscalRegister)?
    @State private var terminal: (any PaymentTerminal)?
    @State private var loading = false

    private var occupied: [TableStatus] { tables.filter(\.occupied) }

    var body: some View {
        List(occupied) { table in
            if let orderId = table.orderId {
                NavigationLink(value: orderId) {
                    HStack {
                        Text(table.name).font(.headline)
                        Spacer()
                        if let covers = table.covers {
                            Text("\(covers) coperti").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .overlay {
            if occupied.isEmpty {
                ContentUnavailableView("Nessun conto aperto", systemImage: "eurosign.circle")
            }
        }
        .navigationDestination(for: UUID.self) { orderId in
            if let fiscal {
                CheckoutView(client: client, orderId: orderId, staffId: staff.id,
                             fiscal: fiscal, terminal: terminal)
            } else {
                ContentUnavailableView("Registratore fiscale non configurato",
                    systemImage: "printer.dotmatrix",
                    description: Text("Aggiungi una RT in Hardware per battere gli scontrini."))
            }
        }
        .navigationTitle("Conti")
        .toolbar { RefreshButton(isLoading: loading) { Task { await load() } } }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let s = try? await TableRepository(client: client).tableStatus() { tables = s }
        if let rows = try? await DeviceRepository(client: client).devices() {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            fiscal = try? await registry.fiscalRegister()
            terminal = try? await registry.paymentTerminal()
        }
    }
}
