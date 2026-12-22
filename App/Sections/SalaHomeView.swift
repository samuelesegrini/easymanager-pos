import SwiftUI
import EMCore
import EMCoreDomain
import EMCheckout
import EMDesignSystem
import EMFloorPlan
import EMFloorPlanUI
import EMOrderTaking
import EMOrderTakingUI

enum SalaHomeNavigation {
    static func shouldDismissOrder(saved: Bool, draftIsEmpty: Bool) -> Bool {
        saved && draftIsEmpty
    }

    /// Preconto e incasso leggono il conto dal server: con righe ancora sul
    /// telefono, o in coda, direbbero al cliente meno di quello che ha preso.
    static func puoChiudere(orderID: UUID?, draftIsEmpty: Bool, inCoda: Int, invio: Bool) -> Bool {
        orderID != nil && draftIsEmpty && inCoda == 0 && !invio
    }
}

struct SalaHomeView: View {
    let floorPlan: any FloorPlanData
    let orderTaking: OrderTakingStores
    let delivery: OrderDelivery
    let hardware: any HardwareAdminData
    let checkout: CheckoutStores
    let staff: Staff
    let repairDelivery: @MainActor @Sendable () async -> Void

    @State private var floor = FloorPlanModel()
    @State private var flow: SalaFlowModel
    @State private var draft = OrderDraft()
    @State private var selected: TavoloServito?
    /// Le comande che aspettano la rete: se ce ne sono, la sala lo deve vedere.
    @State private var pendingOrders = 0
    init(
        floorPlan: any FloorPlanData,
        orderTaking: OrderTakingStores,
        delivery: OrderDelivery,
        hardware: any HardwareAdminData,
        checkout: CheckoutStores,
        preconto: any PrecontoData,
        staff: Staff,
        repairDelivery: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.floorPlan = floorPlan
        self.orderTaking = orderTaking
        self.delivery = delivery
        self.hardware = hardware
        self.checkout = checkout
        _preconti = State(initialValue: PrecontoModel(data: preconto, devices: hardware))
        self.staff = staff
        self.repairDelivery = repairDelivery
        let dependencies = SalaFlowModel.Dependencies.live(
            orderTaking: orderTaking,
            delivery: delivery,
            devices: hardware,
            buildRegistry: { rows in
                await HardwareComposer.buildRegistry(from: rows)
            }
        )
        _flow = State(initialValue: SalaFlowModel(
            staff: staff,
            dependencies: dependencies
        ))
    }

    @State private var preconti: PrecontoModel
    /// Il conto che chi serve sta incassando al tavolo.
    @State private var daIncassare: ContoAlTavolo?

    private struct ContoAlTavolo: Identifiable {
        let id: UUID
        let tavolo: String
    }

    @State private var daAprire: FloorTable?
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
                selected = TavoloServito(table)
            }
        }
        .alert(String(localized: "Quanti coperti?"), isPresented: .constant(daAprire != nil)) {
            TextField(String(localized: "Coperti"), value: $copertiProposti, format: .number)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
            Button(String(localized: "Annulla"), role: .cancel) { daAprire = nil }
            Button(String(localized: "Apri")) {
                selected = daAprire.map(TavoloServito.init)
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
                    await repairDelivery()
                    // Anche quando l'invio fallisce il conteggio va aggiornato: se
                    // è finito in coda, la sala deve vederlo subito.
                    pendingOrders = (try? await delivery.pendingCount()) ?? pendingOrders
                    if saved {
                        if SalaHomeNavigation.shouldDismissOrder(
                            saved: saved, draftIsEmpty: draft.isEmpty
                        ) {
                            selected = nil
                        }
                    }
                }
            }
            .overlay(alignment: .bottom) { banner }
            .esitoPreconto(preconti)
            .toolbar { conto(table) }
            // Quale listino vale lo si sa solo qui: dipende dal tavolo, non
            // dalla postazione. Un tavolo aperto porta il suo, congelato.
            .task { await flow.prepareTable(table) }
        }
        .sheet(item: $daIncassare, onDismiss: { selected = nil }) { conto in
            NavigationStack {
                CassaView(checkout: checkout, devices: hardware, orderID: conto.id,
                          staff: staff, primaNota: nil,
                          titolo: String(localized: "Tavolo \(conto.tavolo)"))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Chiudi") { daIncassare = nil }
                        }
                    }
            }
            // Uno swipe distratto non deve chiudere un incasso a metà.
            .interactiveDismissDisabled()
        }
        .overlay(alignment: .bottom) { banner }
        .overlay(alignment: .top) { offlineBadge }
        // L'invio di una comanda non si torna indietro: il polpastrello lo sente
        // senza dover guardare, che in servizio è la differenza fra accorgersene
        // e non accorgersene.
        .emFeedback(.confermato, trigger: flow.lastMessage)
        .emFeedback(.errore, trigger: flow.lastError)
        .task {
            await floor.start(using: floorPlan)
            await flow.load()
            await repairDelivery()
            pendingOrders = (try? await delivery.pendingCount()) ?? pendingOrders
        }
        .onAppear { Metrics.report(.sala) }
        .onDisappear {
            Metrics.report(.home)
            // Senza questo la channel Realtime resta aperta uscendo dalla sala.
            floor.stopUpdates()
        }
        .onChange(of: selected == nil) { _, atSala in
            Metrics.report(atSala ? .sala : .ordertaking)
        }
    }

    /// Portare il conto e, per chi ha il permesso, incassarlo lì.
    @ToolbarContentBuilder
    private func conto(_ table: TavoloServito) -> some ToolbarContent {
        if let orderID = table.orderId {
            ToolbarItem(placement: .primaryAction) {
                Menu("Conto", systemImage: "eurosign.circle") {
                    PrecontoButton(model: preconti, orderID: orderID, tavolo: table.name)
                    if staff.permissions.contains("cassiere") {
                        Button("Incassa", systemImage: "creditcard") {
                            daIncassare = ContoAlTavolo(id: orderID, tavolo: table.name)
                        }
                    }
                }
                .disabled(!SalaHomeNavigation.puoChiudere(
                    orderID: orderID, draftIsEmpty: draft.isEmpty,
                    inCoda: pendingOrders, invio: flow.sending))
            }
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
            let stato = EMStatus(role: .attesa, symbol: "arrow.triangle.2.circlepath",
                                 label: String(localized: "Comande in attesa di invio"))
            Label("Offline — \(pendingOrders) comande in attesa",
                  systemImage: "arrow.triangle.2.circlepath")
                .font(.callout.bold())
                .foregroundStyle(EMPalette.suFondo)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(EMPalette.fondo(stato.role), in: Capsule())
                .overlay(Capsule().stroke(EMPalette.accento(stato.role), lineWidth: 1.5))
                .padding(.top, 8)
                .accessibilityLabel(Text(stato.label))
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

/// Avviso a comparsa in fondo alla sala. Se l'errore è una stampa fallita porta
/// il pulsante di ristampa.
///
/// Era bianco su vetro tinto: il vetro prende il colore di ciò che ha sotto,
/// quindi il contrasto non si poteva promettere. `EMNotice` usa token con un
/// test dietro.
struct OrderStatusBanner: View {
    let text: String
    let isError: Bool
    /// Azione di ristampa: presente solo quando c'è una comanda da ristampare.
    var reprint: (() -> Void)? = nil
    var reprintDisabled = false

    var body: some View {
        EMNotice(
            EMNoticeState(isError ? .errore : .conferma, text,
                          azione: reprint == nil ? nil
                            : EMNoticeAction(title: String(localized: "Ristampa"),
                                             disabled: reprintDisabled)),
            azione: reprint)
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

// SalaHomeView è un coordinatore: costruisce da sé i modelli dalle interfacce e li
// carica via rete. In preview la rete non risponde, quindi si vede lo stato
// "senza dati / offline" — quello reale quando il backend non c'è. Gli stati
// pieni (griglia, comanda) hanno le loro preview in FloorPlanView e
// OrderTakingView, che sono esattamente ciò che questa schermata mostra.
#Preview("Sala — senza dati / offline") {
    let model = AppModel.preview(.needsSetup)
    NavigationStack {
        SalaHomeView(
            floorPlan: model.data.floorPlan,
            orderTaking: model.data.orderTaking,
            delivery: model.orderDelivery,
            hardware: model.data.hardware,
            checkout: model.data.checkout,
            preconto: model.data.preconto,
            staff: .previewMario,
            repairDelivery: {}
        )
    }
}
#endif
