import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMMoney
import EMCheckout
import EMCheckoutUI
import EMOrderTaking
import EMOrderTakingUI

/// La vendita al banco: entra qualcuno, chiede una bottiglia d'acqua, paga e se
/// ne va.
///
/// È il caso veloce del banco, quello senza parcheggio: si battono le righe, si
/// inviano (la comanda va comunque alla stampante del reparto, che per l'acqua
/// è il bar) e **si resta sullo stesso schermo**, che diventa il conto da
/// incassare. Nessuna navigazione in mezzo: al banco il cliente è lì davanti che
/// aspetta.
///
/// Chi invece vuole parcheggiare torna semplicemente indietro: il conto resta
/// aperto sullo slot e si ritrova in Conti. Sono lo stesso ordine — la
/// differenza fra «vendita rapida» e «scontrino parcheggiato» è solo quando ci
/// si ferma.
struct VenditaBancoView: View {
    let orderTaking: OrderTakingStores
    let checkout: CheckoutStores
    let delivery: OrderDelivery
    let hardware: any HardwareAdminData
    let staff: Staff
    let slot: TableStatus
    let fiscal: (any CheckoutFiscalIssuing)?
    let terminal: (any CheckoutPaymentAuthorizing)?
    let repairDelivery: @MainActor @Sendable () async -> Void

    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    /// L'ordine da incassare: appena valorizzato, questa schermata smette di
    /// essere una presa comanda e diventa il conto.
    @State private var daIncassare: UUID?
    @State private var avviso: String?
    init(orderTaking: OrderTakingStores, checkout: CheckoutStores,
         delivery: OrderDelivery, hardware: any HardwareAdminData,
         staff: Staff, slot: TableStatus,
         fiscal: (any CheckoutFiscalIssuing)?, terminal: (any CheckoutPaymentAuthorizing)?,
         repairDelivery: @escaping @MainActor @Sendable () async -> Void) {
        self.orderTaking = orderTaking
        self.checkout = checkout
        self.delivery = delivery
        self.hardware = hardware
        self.staff = staff
        self.slot = slot
        self.fiscal = fiscal
        self.terminal = terminal
        self.repairDelivery = repairDelivery
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: .live(
                orderTaking: orderTaking,
                delivery: delivery,
                devices: hardware,
                buildRegistry: { rows in await HardwareComposer.buildRegistry(from: rows) })))
    }

    var body: some View {
        Group {
            if let daIncassare {
                if let fiscal {
                    CheckoutView(model: checkout.model(
                        orderID: daIncassare,
                        staffID: staff.id,
                        fiscal: fiscal,
                        terminal: terminal
                    ))
                } else {
                    ContentUnavailableView("Registratore fiscale non configurato",
                        systemImage: "printer.dotmatrix",
                        description: Text("Aggiungi una RT in Hardware per battere gli scontrini."))
                }
            } else {
                OrderTakingView(
                    tableId: slot.tableId,
                    tableName: slot.name,
                    categories: flow.categories,
                    items: flow.pricedItems,
                    draft: draft,
                    isSending: flow.sending,
                    canSetPrice: staff.permissions.contains("prezzo_libero"),
                    priceLists: flow.priceLists,
                    currentPriceListID: flow.currentPriceListId,
                    onPriceListChange: { nuovo in
                        Task { await flow.changePriceList(nuovo, table: TavoloServito(slot), covers: 1) }
                    },
                    comboGroups: flow.comboGroups,
                    comboOptions: flow.comboOptions
                ) {
                    Task { await inviaEIncassa() }
                }
                .safeAreaInset(edge: .top) { sceltaCanale }
                .overlay(alignment: .bottom) { banner }
            }
        }
        .task {
            await flow.load()
            await flow.prepareTable(TavoloServito(slot))
        }
    }

    /// Al banco o da portare via: si sceglie prima di battere, perché cambia
    /// listino e coperto. Dopo il primo invio il canale è fissato.
    /// Su un conto ripreso da Conti il canale è già deciso e non si mostra.
    @ViewBuilder
    private var sceltaCanale: some View {
        if slot.orderId == nil {
        Picker("Canale", selection: Binding(
            get: { flow.channel },
            set: { nuovo in Task { await flow.changeChannel(nuovo, table: TavoloServito(slot)) } }
        )) {
            Text("Al banco").tag(EMOrderTaking.OrderChannel.sala)
            Text("Asporto").tag(EMOrderTaking.OrderChannel.asporto)
        }
        .pickerStyle(.segmented)
        .disabled(flow.sending || flow.lastDelivery != nil)
        .padding(.horizontal)
        .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let messaggio = avviso ?? flow.lastError {
            EMNotice(EMNoticeState(.errore, messaggio)).padding()
        }
    }

    /// Invia la comanda e passa dritto al conto.
    ///
    /// L'ordine lo si ritrova con `open_order`, che è idempotente: sullo slot
    /// appena battuto restituisce l'ordine che l'invio ha creato, non un secondo.
    /// Se l'invio non è andato a buon fine non si passa al conto — incassare un
    /// ordine che il server non ha salvato darebbe uno scontrino senza righe.
    private func inviaEIncassa() async {
        let salvata = await flow.send(draft: draft, table: TavoloServito(slot), covers: 1)
        await repairDelivery()
        guard salvata else { return }
        guard flow.lastDelivery?.isAuthoritativelyDelivered == true else {
            avviso = String(localized: "Comanda in attesa della rete: il conto si potrà incassare dopo la conferma.")
            return
        }
        do {
            daIncassare = try await orderTaking.session
                .openOrder(tableID: slot.tableId, covers: 1, waiterID: staff.id)
        } catch {
            // La vendita è salva: il conto si riprende da Conti, dove lo slot
            // adesso risulta occupato.
            avviso = String(localized: "Comanda salvata, ma il conto non si è aperto: riprendilo da Conti.")
        }
    }
}

private extension DeliveryOutcome {
    var isAuthoritativelyDelivered: Bool {
        switch self {
        case .delivered, .deliveredPendingCleanup: true
        case .queued, .rejected: false
        }
    }
}
