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

/// Legge la bozza nel proprio `body`: letta dentro `.toolbar`, il menu non si
/// aggiornava quando si aggiungeva un piatto e restava attivo.
private struct ContoSpento: ViewModifier {
    let orderID: UUID
    let draft: OrderDraft
    let inCoda: Int
    let flow: SalaFlowModel

    func body(content: Content) -> some View {
        content.disabled(!SalaHomeNavigation.puoChiudere(
            orderID: orderID, draftIsEmpty: draft.isEmpty,
            inCoda: inCoda, invio: flow.sending))
    }
}

struct SalaHomeView: View {
    let floorPlan: any FloorPlanData
    let orderTaking: OrderTakingStores
    let delivery: OrderDelivery
    let hardware: any HardwareAdminData
    let checkout: CheckoutStores
    let servizio: any ServizioData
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
        register: any RegisterData,
        servizio: any ServizioData,
        tables: any FloorAdminData,
        staff: Staff,
        repairDelivery: @escaping @MainActor @Sendable () async -> Void
    ) {
        self.floorPlan = floorPlan
        self.orderTaking = orderTaking
        self.delivery = delivery
        self.hardware = hardware
        self.checkout = checkout
        _preconti = State(initialValue: PrecontoModel(data: preconto, devices: hardware))
        self.servizio = servizio
        _aperto = State(initialValue: TavoloApertoModel(register: register, servizio: servizio))
        _attesa = State(initialValue: ListaAttesaModel(data: servizio, floor: tables, staffID: staff.id))
        datiPreconto = preconto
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
    private let datiPreconto: any PrecontoData
    /// Righe già inviate e ospiti del tavolo che si sta servendo.
    @State private var aperto: TavoloApertoModel
    @State private var attesa: ListaAttesaModel
    @State private var attesaAperta = false
    @State private var foglioAperto = false
    /// Chi si è appena seduto dalla lista: la sua comanda si apre a foglio chiuso.
    @State private var appenaSeduto: TavoloServito?
    /// Il tavolo toccato che è ancora da sparecchiare.
    @State private var daPulire: FloorTable?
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
            if table.covers == nil, table.cleaningSince != nil {
                daPulire = table
            } else if table.covers == nil {
                apri(table)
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
        .confirmationDialog(
            "Tavolo \(daPulire?.name ?? "") da pulire",
            isPresented: Binding { daPulire != nil } set: { if !$0 { daPulire = nil } },
            titleVisibility: .visible, presenting: daPulire
        ) { table in
            Button("È pulito") { Task { await pulisci(table) } }
            Button("Apri il tavolo") { apri(table) }
        }
        .navigationTitle("Sala")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Lista d'attesa", systemImage: "person.line.dotted.person") { attesaAperta = true }
                    .badge(attesa.gruppi.count)
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Foglio del servizio", systemImage: "doc.plaintext") { foglioAperto = true }
            }
        }
        .sheet(isPresented: $attesaAperta, onDismiss: {
            guard let tavolo = appenaSeduto else { return }
            appenaSeduto = nil
            draft.clear()
            selected = tavolo
        }) {
            ListaAttesaView(model: attesa) { tavolo in
                appenaSeduto = tavolo
                attesaAperta = false
            }
        }
        .sheet(isPresented: $foglioAperto) {
            FoglioServizioView(data: servizio, preconto: datiPreconto)
        }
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
                comboOptions: flow.comboOptions,
                sentLines: aperto.righe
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
                        } else {
                            // Restano righe da inviare: quelle partite passano
                            // subito fra le già inviate.
                            await aperto.carica(ordine: ordine(di: table))
                        }
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { OspitiDelTavolo(model: aperto) }
            .overlay(alignment: .bottom) { banner }
            .esitoPreconto(preconti)
            .toolbar { conto(table) }
            // Quale listino vale lo si sa solo qui: dipende dal tavolo, non
            // dalla postazione. Un tavolo aperto porta il suo, congelato.
            .task { await flow.prepareTable(table) }
            // La mappa cambia quando un piatto è pronto o viene servito: con lei si
            // rileggono le righe già inviate, finché si resta sul tavolo.
            .task(id: floor.allTables) { await aperto.carica(ordine: ordine(di: table)) }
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
        // Un tavolo che si apre, si chiude o si pulisce cambia le proposte.
        .task(id: floor.allTables) { await attesa.carica(inSilenzio: true) }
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

    private func apri(_ table: FloorTable) {
        copertiProposti = table.seats
        daAprire = table
    }

    private func pulisci(_ table: FloorTable) async {
        do {
            try await servizio.pulito(tavolo: table.tableId)
        } catch {
            flow.lastError = error.displayMessage
        }
    }

    /// Il conto aperto sul tavolo: quello con cui ci si è entrati, o quello nato
    /// con il primo invio.
    private func ordine(di table: TavoloServito) -> UUID? {
        table.orderId ?? floor.allTables.first { $0.tableId == table.tableId }?.orderId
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
                .modifier(ContoSpento(orderID: orderID, draft: draft,
                                      inCoda: pendingOrders, flow: flow))
            }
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
            register: model.data.register,
            servizio: model.data.servizio,
            tables: model.data.floor,
            staff: .previewMario,
            repairDelivery: {}
        )
    }
}
#endif
