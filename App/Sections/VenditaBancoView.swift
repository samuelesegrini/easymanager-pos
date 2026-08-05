import SwiftUI
import EMCore
import EMHardwareKit
import EMCheckout
import EMOrderTaking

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
    let client: SupabaseClient
    let staff: Staff
    let slot: TableStatus
    let fiscal: (any FiscalRegister)?
    let terminal: (any PaymentTerminal)?

    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    /// L'ordine da incassare: appena valorizzato, questa schermata smette di
    /// essere una presa comanda e diventa il conto.
    @State private var daIncassare: UUID?
    @State private var errore: String?
    private let queue: PendingWriteQueue

    init(client: SupabaseClient, staff: Staff, slot: TableStatus,
         fiscal: (any FiscalRegister)?, terminal: (any PaymentTerminal)?) {
        self.client = client
        self.staff = staff
        self.slot = slot
        self.fiscal = fiscal
        self.terminal = terminal
        let orders = OrderRepository(client: client)
        let queue = OfflineOrderQueue.make(orders: orders)
        self.queue = queue
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: .live(
                menu: MenuRepository(client: client),
                devices: DeviceRepository(client: client),
                orders: orders,
                queue: queue,
                buildRegistry: { rows in await HardwareComposer.buildRegistry(from: rows) })))
    }

    var body: some View {
        Group {
            if let daIncassare {
                if let fiscal {
                    CheckoutView(client: client, orderId: daIncassare, staffId: staff.id,
                                 fiscal: fiscal, terminal: terminal)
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
                        Task { await flow.changePriceList(nuovo, table: slot, covers: 1) }
                    },
                    comboGroups: flow.comboGroups,
                    comboOptions: flow.comboOptions
                ) {
                    Task { await inviaEIncassa() }
                }
                .overlay(alignment: .bottom) { banner }
            }
        }
        .task {
            await flow.load()
            await flow.prepareTable(slot)
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let messaggio = errore ?? flow.lastError {
            Text(messaggio)
                .font(.footnote)
                .padding(8)
                .background(.red.opacity(0.15), in: .rect(cornerRadius: 8))
                .padding()
        }
    }

    /// Invia la comanda e passa dritto al conto.
    ///
    /// L'ordine lo si ritrova con `open_order`, che è idempotente: sullo slot
    /// appena battuto restituisce l'ordine che l'invio ha creato, non un secondo.
    /// Se l'invio non è andato a buon fine non si passa al conto — incassare un
    /// ordine che il server non ha salvato darebbe uno scontrino senza righe.
    private func inviaEIncassa() async {
        let salvata = await flow.send(draft: draft, table: slot, covers: 1)
        guard salvata else { return }
        do {
            daIncassare = try await OrderRepository(client: client)
                .openOrder(tableId: slot.tableId, covers: 1, waiterId: staff.id)
        } catch {
            // La vendita è salva: il conto si riprende da Conti, dove lo slot
            // adesso risulta occupato.
            errore = String(localized: "Comanda salvata, ma il conto non si è aperto: riprendilo da Conti.")
        }
    }
}
