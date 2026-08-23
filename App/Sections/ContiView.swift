import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMCheckout
import EMOrderTaking

/// I conti aperti visti dalla cassa: gli scontrini parcheggiati al banco in
/// cima, i tavoli sotto. Un tap apre il conto da chiudere.
///
/// Registratore fiscale e POS si risolvono dai dispositivi della postazione (la
/// RT batte lo scontrino; il POS, se configurato, incassa senza ridigitare).
struct ContiView: View {
    let floor: any FloorAdminData
    let devices: any HardwareAdminData
    let register: any RegisterData
    let checkout: CheckoutStores
    let orderTaking: OrderTakingStores
    let delivery: OrderDelivery
    let staff: Staff
    let repairDelivery: @MainActor @Sendable () async -> Void

    @State private var statuses: [TableStatus] = []
    @State private var fiscal: (any FiscalDevice)?
    @State private var terminal: (any PaymentDevice)?
    @State private var loading = false
    @State private var daSvuotare: TableStatus?
    @State private var errore: String?

    private var occupied: [TableStatus] { statuses.filter { $0.occupied && !$0.isCounter } }
    private var parcheggiati: [TableStatus] { statuses.filter { $0.occupied && $0.isCounter } }
    private var slotLiberi: [TableStatus] { statuses.filter { !$0.occupied && $0.isCounter } }
    private var haBanco: Bool { statuses.contains(where: \.isCounter) }

    var body: some View {
        List {
            // Il banco sta in cima perché al banco è lì che si lavora: si
            // parcheggia un conto, si incassa il caffè veloce, si riprende.
            if haBanco {
                Section("Banco") {
                    ForEach(parcheggiati) { slot in
                        if let orderId = slot.orderId {
                            NavigationLink(value: orderId) {
                                Label(slot.name, systemImage: "tray.full")
                            }
                            .swipeActions {
                                Button("Svuota", systemImage: "trash", role: .destructive) {
                                    daSvuotare = slot
                                }
                            }
                        }
                    }
                    // Uno slot libero è dove si batte una vendita al banco: chi
                    // entra, prende una bottiglia d'acqua, paga e se ne va.
                    // Senza questo tap il banco saprebbe solo tenere i conti
                    // che qualcun altro ha aperto — e nessuno poteva aprirli,
                    // perché la mappa di sala le sale di banco non le mostra.
                    ForEach(slotLiberi) { slot in
                        NavigationLink(value: slot) {
                            Label(slot.name, systemImage: "tray")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                ForEach(occupied) { table in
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
            } header: {
                // L'intestazione serve solo a distinguere dal banco: dove il
                // banco non c'è, una sezione sola non ha bisogno di un titolo.
                if haBanco { Text("Tavoli") }
            }

            if let errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
        }
        .overlay {
            if occupied.isEmpty && parcheggiati.isEmpty {
                ContentUnavailableView("Nessun conto aperto", systemImage: "eurosign.circle")
            }
        }
        .navigationDestination(for: TableStatus.self) { slot in
            VenditaBancoView(
                orderTaking: orderTaking,
                checkout: checkout,
                delivery: delivery,
                staff: staff,
                slot: slot,
                fiscal: fiscal,
                terminal: terminal,
                repairDelivery: repairDelivery
            )
        }
        .navigationDestination(for: UUID.self) { orderId in
            if let fiscal {
                CheckoutView(model: checkout.model(
                    orderID: orderId,
                    staffID: staff.id,
                    fiscal: fiscal,
                    terminal: terminal
                ))
            } else {
                ContentUnavailableView("Registratore fiscale non configurato",
                    systemImage: "printer.dotmatrix",
                    description: Text("Aggiungi una RT in Hardware per battere gli scontrini."))
            }
        }
        .navigationTitle("Conti")
        .toolbar { RefreshButton(isLoading: loading) { Task { await load() } } }
        // Le righe sono già andate in cucina: svuotare non è un gesto da fare
        // per sbaglio con uno swipe.
        .confirmationDialog("Svuotare il conto \(daSvuotare?.name ?? "")?",
                            isPresented: .constant(daSvuotare != nil),
                            titleVisibility: .visible) {
            Button("Svuota", role: .destructive) {
                if let slot = daSvuotare { Task { await svuota(slot) } }
                daSvuotare = nil
            }
            Button("Annulla", role: .cancel) { daSvuotare = nil }
        } message: {
            Text("Le righe già inviate restano nello storico, ma il conto sparisce e lo slot torna libero.")
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let s = try? await floor.openTables() { statuses = s }
        if let rows = try? await devices.active() {
            let registry = await HardwareComposer.buildRegistry(from: rows)
            fiscal = try? await registry.fiscal()
            terminal = try? await registry.payment()
        }
    }

    /// Annulla un conto parcheggiato. Se ha già degli incassi il server rifiuta:
    /// lo si dice invece di nascondere il bottone, perché la strada giusta — il
    /// reso — è un'altra e va nominata.
    private func svuota(_ slot: TableStatus) async {
        guard let orderId = slot.orderId else { return }
        do {
            try await register.cancelOrder(orderId)
            errore = nil
            await load()
        } catch {
            errore = String(localized: "Il conto \(slot.name) ha già degli incassi: si chiude con un reso, non svuotandolo.")
        }
    }
}
