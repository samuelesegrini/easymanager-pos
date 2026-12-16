import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMMoney
import EMCheckout
import EMCheckoutUI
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

    @State private var model: ContiModel
    @State private var daSvuotare: TableStatus?

    init(
        floor: any FloorAdminData,
        devices: any HardwareAdminData,
        register: any RegisterData,
        checkout: CheckoutStores,
        orderTaking: OrderTakingStores,
        delivery: OrderDelivery,
        staff: Staff,
        repairDelivery: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.floor = floor
        self.devices = devices
        self.register = register
        self.checkout = checkout
        self.orderTaking = orderTaking
        self.delivery = delivery
        self.staff = staff
        self.repairDelivery = repairDelivery
        _model = State(wrappedValue: ContiModel(
            floor: floor, devices: devices, register: register
        ))
    }

    private var haBanco: Bool { model.tavoli.contains(where: \.isCounter) }

    var body: some View {
        List {
            // Il banco sta in cima perché al banco è lì che si lavora: si
            // parcheggia un conto, si incassa il caffè veloce, si riprende.
            if haBanco {
                Section("Banco") {
                    ForEach(model.parcheggiati) { slot in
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
                    ForEach(model.slotLiberi) { slot in
                        NavigationLink(value: slot) {
                            Label(slot.name, systemImage: "tray")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section {
                ForEach(model.occupati) { table in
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

            if let errore = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
        }
        .overlay {
            if model.occupati.isEmpty && model.parcheggiati.isEmpty {
                ContentUnavailableView("Nessun conto aperto", systemImage: "eurosign.circle")
            }
        }
        .navigationDestination(for: TableStatus.self) { slot in
            VenditaBancoView(
                orderTaking: orderTaking,
                checkout: checkout,
                delivery: delivery,
                hardware: devices,
                staff: staff,
                slot: slot,
                fiscal: model.fiscal,
                terminal: model.terminal,
                repairDelivery: repairDelivery
            )
        }
        .navigationDestination(for: UUID.self) { orderId in
            if let fiscal = model.fiscal {
                CheckoutView(model: checkout.model(
                    orderID: orderId,
                    staffID: staff.id,
                    fiscal: fiscal,
                    terminal: model.terminal
                ))
            } else {
                ContentUnavailableView("Registratore fiscale non configurato",
                    systemImage: "printer.dotmatrix",
                    description: Text("Aggiungi una RT in Hardware per battere gli scontrini."))
            }
        }
        .navigationTitle("Conti")
        .toolbar { RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } } }
        // Le righe sono già andate in cucina: svuotare non è un gesto da fare
        // per sbaglio con uno swipe.
        .confirmationDialog("Svuotare il conto \(daSvuotare?.name ?? "")?",
                            isPresented: .constant(daSvuotare != nil),
                            titleVisibility: .visible) {
            Button("Svuota", role: .destructive) {
                if let slot = daSvuotare { Task { await model.svuota(slot) } }
                daSvuotare = nil
            }
            Button("Annulla", role: .cancel) { daSvuotare = nil }
        } message: {
            Text("Le righe già inviate restano nello storico, ma il conto sparisce e lo slot torna libero.")
        }
        .task { await model.carica() }
    }
}
