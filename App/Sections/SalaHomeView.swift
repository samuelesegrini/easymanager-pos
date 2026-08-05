import SwiftUI
import EMCore
import EMFloorPlanManager
import EMOrderTaking

enum SalaHomeNavigation {
    static func shouldDismissOrder(saved: Bool, draftIsEmpty: Bool) -> Bool {
        saved && draftIsEmpty
    }
}

struct SalaHomeView: View {
    let client: SupabaseClient
    let staff: Staff

    @State private var floor = FloorPlanModel()
    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    @State private var selected: TableStatus?
    /// Le comande che aspettano la rete: se ce ne sono, la sala lo deve vedere.
    @State private var pendingOrders = 0
    private let queue: PendingWriteQueue

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
        let orders = OrderRepository(client: client)
        let queue = OfflineOrderQueue.make(orders: orders)
        self.queue = queue
        let dependencies = SalaFlowModel.Dependencies.live(
            menu: MenuRepository(client: client),
            devices: DeviceRepository(client: client),
            orders: orders,
            queue: queue,
            buildRegistry: { rows in
                await HardwareComposer.buildRegistry(from: rows)
            }
        )
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: dependencies
        ))
    }

    @State private var daAprire: TableStatus?
    @State private var copertiProposti = 1

    var body: some View {
        FloorPlanView(model: floor) { table in
            draft.clear()
            // Un tavolo già aperto ha i suoi coperti congelati sull'ordine: non
            // si richiedono. Uno libero sì, perché da qui in poi sono denaro.
            if table.covers == nil {
                copertiProposti = table.seats
                daAprire = table
            } else {
                selected = table
            }
        }
        .alert(String(localized: "Quanti coperti?"), isPresented: .constant(daAprire != nil)) {
            TextField(String(localized: "Coperti"), value: $copertiProposti, format: .number)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Button(String(localized: "Annulla"), role: .cancel) { daAprire = nil }
            Button(String(localized: "Apri")) {
                selected = daAprire
                daAprire = nil
            }
        } message: {
            Text("Il coperto si addebita a persona: i posti del tavolo sono solo una proposta.")
        }
        .navigationTitle("Sala")
        .navigationDestination(item: $selected) { table in
            OrderTakingView(
                tableId: table.tableId,
                tableName: table.name,
                categories: flow.categories,
                // I prezzi del listino in vigore, non quelli di menù: il tasto
                // del piatto e il conto devono dire lo stesso numero.
                items: flow.pricedItems,
                draft: draft,
                isSending: flow.sending,
                canSetPrice: flow.staff.permissions.contains("prezzo_libero"),
                priceLists: flow.priceLists,
                currentPriceListID: flow.currentPriceListId,
                onPriceListChange: { nuovo in
                    Task { await flow.changePriceList(nuovo, table: table,
                                                      covers: copertiProposti) }
                },
                comboGroups: flow.comboGroups,
                comboOptions: flow.comboOptions
            ) {
                Task {
                    let saved = await flow.send(draft: draft, table: table,
                                                covers: copertiProposti)
                    // Anche quando l'invio fallisce il conteggio va aggiornato: se
                    // è finito in coda, la sala deve vederlo subito.
                    pendingOrders = await queue.pendingCount
                    if saved {
                        await floor.load(using: TableRepository(client: client))
                        if SalaHomeNavigation.shouldDismissOrder(
                            saved: saved, draftIsEmpty: draft.isEmpty
                        ) {
                            selected = nil
                        }
                    }
                }
            }
            .overlay(alignment: .bottom) { banner }
            // Quale listino vale lo si sa solo qui: dipende dal tavolo, non
            // dalla postazione. Un tavolo aperto porta il suo, congelato.
            .task { await flow.prepareTable(table) }
        }
        .overlay(alignment: .bottom) { banner }
        .overlay(alignment: .top) { offlineBadge }
        .task {
            await floor.startLiveUpdates(client: client)
            await flow.load()
            // Se qualcosa era rimasto in coda, la rete è tornata: si riprova.
            await queue.flush()
            pendingOrders = await queue.pendingCount
        }
        .onAppear { Metrics.report(.sala) }
        .onDisappear {
            Metrics.report(.home)
            // Senza questo la channel Realtime resta aperta uscendo dalla sala.
            Task { await floor.stopLiveUpdates() }
        }
        .onChange(of: selected == nil) { _, atSala in
            Metrics.report(atSala ? .sala : .ordertaking)
        }
    }

    /// L'avviso richiesto dalla spec §3: «offline — N comande in attesa».
    ///
    /// Sta in alto e non si può chiudere finché la coda non è vuota: è
    /// un'informazione che il servizio deve avere sempre sott'occhio, non una
    /// notifica da scartare.
    @ViewBuilder
    private var offlineBadge: some View {
        if pendingOrders > 0 {
            Label("Offline — \(pendingOrders) comande in attesa",
                  systemImage: "arrow.triangle.2.circlepath")
                .font(.callout.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.orange, in: Capsule())
                .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let error = flow.lastError {
            OrderStatusBanner(
                text: error,
                isError: true,
                reprint: flow.lastPrintFailures.isEmpty
                    ? nil : { Task { await flow.reprintFailedTickets() } },
                reprintDisabled: flow.sending)
        } else if let message = flow.lastMessage {
            OrderStatusBanner(text: message, isError: false)
        }
    }
}

/// Avviso a comparsa in fondo alla sala: verde per un invio riuscito, rosso per
/// un errore. Se l'errore è una stampa fallita mostra il pulsante di ristampa.
struct OrderStatusBanner: View {
    let text: String
    let isError: Bool
    /// Azione di ristampa: presente solo quando c'è una comanda da ristampare.
    var reprint: (() -> Void)? = nil
    var reprintDisabled = false

    @State private var daAprire: TableStatus?
    @State private var copertiProposti = 1

    var body: some View {
        VStack(spacing: 8) {
            Text(text)
            if let reprint {
                Button("Ristampa", action: reprint)
                    .buttonStyle(.borderedProminent)
                    .disabled(reprintDisabled)
            }
        }
        .padding()
        .foregroundStyle(.white)
        .glassEffect(.regular.tint(isError ? .red : .green),
                     in: RoundedRectangle(cornerRadius: 10))
        .padding()
    }
}

#if DEBUG
// Il banner è l'unico pezzo di UI di SalaHomeView con stati propri, e nella
// vista intera non è pilotabile (la `.task` sovrascrive lo stato iniettato):
// estratto qui, le sue varianti si vedono in isolamento e veloci.
#Preview("Banner — stampa fallita", traits: .sizeThatFitsLayout) {
    OrderStatusBanner(text: "Comanda salvata, ma stampa fallita — cucina: nessuna risposta.",
                      isError: true, reprint: {})
}

#Preview("Banner — esito incerto", traits: .sizeThatFitsLayout) {
    OrderStatusBanner(text: "Esito incerto: reinvia dallo stesso tavolo, non crea doppioni.",
                      isError: true)
}

#Preview("Banner — inviata", traits: .sizeThatFitsLayout) {
    OrderStatusBanner(text: "Comanda inviata.", isError: false)
}

// SalaHomeView è un coordinatore: costruisce da sé i modelli dal client e li
// carica via rete. In preview la rete non risponde, quindi si vede lo stato
// "senza dati / offline" — quello reale quando il backend non c'è. Gli stati
// pieni (griglia, comanda) hanno le loro preview in FloorPlanView e
// OrderTakingView, che sono esattamente ciò che questa schermata mostra.
#Preview("Sala — senza dati / offline") {
    NavigationStack {
        SalaHomeView(client: AppModel.preview(.needsSetup).client, staff: .previewMario)
    }
}
#endif
