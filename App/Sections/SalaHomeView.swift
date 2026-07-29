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

    init(client: SupabaseClient, staff: Staff) {
        self.client = client
        self.staff = staff
        let dependencies = SalaFlowModel.Dependencies.live(
            menu: MenuRepository(client: client),
            devices: DeviceRepository(client: client),
            orders: OrderRepository(client: client),
            buildRegistry: { rows in
                await HardwareComposer.buildRegistry(from: rows)
            }
        )
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: dependencies
        ))
    }

    var body: some View {
        FloorPlanView(model: floor) { table in
            draft.clear()
            selected = table
        }
        .navigationTitle("Sala")
        .navigationDestination(item: $selected) { table in
            OrderTakingView(
                tableId: table.tableId,
                tableName: table.name,
                categories: flow.categories,
                items: flow.items,
                draft: draft,
                isSending: flow.sending
            ) {
                Task {
                    let saved = await flow.send(draft: draft, table: table)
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
        }
        .overlay(alignment: .bottom) { banner }
        .task {
            await floor.startLiveUpdates(client: client)
            await flow.load()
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
