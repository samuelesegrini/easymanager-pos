public import EMOrderTaking
public import Foundation
public import SwiftUI
internal import EMDesignSystem
internal import EMMoney
#if DEBUG
// Le preview usano le fixture pubbliche del prodotto di test.
internal import EMOrderTakingTesting
#endif

enum OrderTakingViewState {
    static let sendingAnnouncement = "Invio comanda in corso"

    /// Il cameriere deve sapere che il prossimo tasto rispedisce l'invio
    /// rimasto in sospeso, non quello che ha davanti adesso.
    static func pendingSubmissionNotice(_ quantity: Int) -> String {
        "Invio in sospeso: \(quantity) "
            + (quantity == 1 ? "riga già partita" : "righe già partite")
            + " in attesa di conferma. Il prossimo invio rispedisce quelle."
    }

    static func allowsDraftInteraction(isSending: Bool) -> Bool {
        !isSending
    }

    static func reconciledCategorySelection(
        _ currentSelection: UUID?, categories: [MenuCategory]
    ) -> UUID? {
        guard let first = categories.first else { return nil }
        guard let currentSelection,
              categories.contains(where: { $0.id == currentSelection }) else {
            return first.id
        }
        return currentSelection
    }

    static func setting(
        _ variant: MenuItem.Variant, selected: Bool, in selection: Set<MenuItem.Variant>
    ) -> Set<MenuItem.Variant> {
        var updated = selection
        if selected {
            updated.insert(variant)
        } else {
            updated.remove(variant)
        }
        return updated
    }

    /// Tocca una variante di un gruppo rispettandone il massimo.
    ///
    /// Con «scegli una» un'altra opzione vuol dire cambiare idea, e sostituisce;
    /// con più scelte ammesse, a gruppo pieno bisogna prima toglierne una.
    static func toggling(
        _ variant: MenuItem.Variant, in group: MenuItem.VariantGroup,
        selection: Set<MenuItem.Variant>
    ) -> Set<MenuItem.Variant> {
        if selection.contains(variant) { return selection.subtracting([variant]) }
        let chosen = selection.filter { $0.group == group.name }
        if group.maxChoices == 1 { return selection.subtracting(chosen).union([variant]) }
        return chosen.count < group.maxChoices ? selection.union([variant]) : selection
    }

    /// Una riga già in cucina, con le scelte del suo menù composto.
    struct SentLine: Identifiable, Equatable {
        let line: OrderLine
        let choices: [OrderLine]
        var id: UUID { line.id }
    }

    /// Le righe già inviate come si leggono al tavolo: per portata, poi
    /// nell'ordine in cui sono partite, con le scelte sotto il loro menù.
    static func sentLines(_ lines: [OrderLine]) -> [SentLine] {
        let choices = Dictionary(grouping: lines.filter { $0.parentLineId != nil }) { $0.parentLineId }
        return lines.filter { $0.parentLineId == nil }
            .sorted { ($0.course, $0.createdAt, $0.itemName) < ($1.course, $1.createdAt, $1.itemName) }
            .map { SentLine(line: $0, choices: choices[$0.id] ?? []) }
    }

    /// A che punto è una riga già inviata.
    static func progress(of line: OrderLine) -> EMStatus {
        if line.isHeld {
            return EMStatus(role: .programmato, symbol: "pause.circle",
                            label: String(localized: "In attesa", bundle: .module), priority: 0)
        }
        return switch line.status {
        case .inviata:
            EMStatus(role: .corso, symbol: "paperplane",
                     label: String(localized: "In cucina", bundle: .module), priority: 0)
        case .inPreparazione:
            EMStatus(role: .corso, symbol: "flame",
                     label: String(localized: "In preparazione", bundle: .module), priority: 0)
        case .pronta:
            EMStatus(role: .richiamo, symbol: "bell.badge.fill",
                     label: String(localized: "Pronta", bundle: .module), priority: 0)
        case .servita:
            EMStatus(role: .quiete, symbol: "checkmark",
                     label: String(localized: "Servita", bundle: .module), priority: 0)
        }
    }

    static func formattedVariantDelta(_ priceDeltaCents: Int) -> String {
        let formatted = Money(cents: priceDeltaCents).formatted()
        return priceDeltaCents > 0 ? "+\(formatted)" : formatted
    }
}

/// La schermata di presa comanda per un tavolo.
///
/// Mostra le categorie e i piatti del menù e la bozza corrente, adattandosi tra
/// layout compatto e esteso. Modifica una `OrderDraft` e delega l'invio al
/// chiamante con `onSend`; segnala anche gli invii rimasti in sospeso per il
/// tavolo, così un reinvio non sorprende il cameriere.
public struct OrderTakingView: View {
    let tableId: UUID
    let tableName: String
    let categories: [MenuCategory]
    let items: [MenuItem]
    let draft: OrderDraft
    let isSending: Bool
    /// `true` se chi sta prendendo la comanda ha il permesso `prezzo_libero`.
    ///
    /// Il server resta l'autorità e rifiuta comunque chi non ce l'ha: qui si
    /// evita solo di far compiere un gesto che tornerebbe indietro con un
    /// rifiuto. Chiuso di default, così una postazione non aggiornata nasconde
    /// la voce invece di offrirla.
    let canSetPrice: Bool
    /// I listini fra cui si può passare al volo. Vuoto = nessun listino
    /// configurato, e il picker non compare affatto.
    let priceLists: [PriceList]
    /// Il listino in vigore su questo tavolo; `nil` sono i prezzi di menù.
    let currentPriceListID: UUID?
    /// Chiamata quando il cameriere sceglie un altro listino. Il server può
    /// rifiutare (serve `prezzo_libero`): chi la riceve deve rileggere lo stato,
    /// non dare per scontato che il cambio sia passato.
    let onPriceListChange: (UUID?) -> Void
    /// I gruppi di scelta dei menù composti, per tutto il menù; vuoto se il
    /// locale non ne ha.
    let comboGroups: [ComboGroup]
    /// Le opzioni di quei gruppi.
    let comboOptions: [ComboOption]
    /// Le righe già partite per questo tavolo: si leggono sotto la bozza, per
    /// non ordinare due volte la stessa cosa.
    let sentLines: [OrderLine]
    let onSend: () -> Void

    @State private var selectedCategoryID: UUID?
    @State private var configuringItem: MenuItem?
    @State private var isShowingDraftSummary = false
    @State private var rejectedLineWarning: String?
    @State private var editing: LineEdit?
    @State private var editText = ""

    /// La correzione in corso su una riga: quale riga e quale campo.
    ///
    /// Quantità, prezzo e nome passano tutti da un tocco lungo sulla riga invece
    /// che da tre controlli sempre a schermo: in servizio la colonna di destra
    /// deve restare leggibile, e queste tre cose si usano di rado.
    private struct LineEdit: Identifiable {
        enum Kind { case quantita, prezzo, nome }
        let id: UUID
        let kind: Kind
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Crea la schermata di presa comanda.
    /// - Parameters:
    ///   - tableId: Il tavolo servito.
    ///   - tableName: Il nome del tavolo, in intestazione.
    ///   - categories: Le categorie del menù.
    ///   - items: I piatti del menù.
    ///   - draft: La bozza da comporre.
    ///   - isSending: `true` mentre un invio è in corso, per bloccare l'interazione.
    ///   - canSetPrice: `true` se chi serve ha il permesso `prezzo_libero`.
    ///   - priceLists: I listini disponibili; vuoto nasconde il picker.
    ///   - currentPriceListID: Il listino in vigore sul tavolo.
    ///   - onPriceListChange: Chiamata quando si sceglie un altro listino.
    ///   - comboGroups: I gruppi di scelta dei combo disponibili.
    ///   - comboOptions: Le opzioni appartenenti ai gruppi combo.
    ///   - sentLines: Le righe già inviate per il tavolo; vuoto non mostra niente.
    ///   - onSend: Chiamata quando il cameriere conferma l'invio.
    public init(tableId: UUID, tableName: String,
                categories: [MenuCategory], items: [MenuItem],
                draft: OrderDraft, isSending: Bool,
                canSetPrice: Bool = false,
                priceLists: [PriceList] = [],
                currentPriceListID: UUID? = nil,
                onPriceListChange: @escaping (UUID?) -> Void = { _ in },
                comboGroups: [ComboGroup] = [],
                comboOptions: [ComboOption] = [],
                sentLines: [OrderLine] = [],
                onSend: @escaping () -> Void) {
        self.tableId = tableId
        self.tableName = tableName
        self.categories = categories
        self.items = items
        self.draft = draft
        self.isSending = isSending
        self.canSetPrice = canSetPrice
        self.priceLists = priceLists
        self.currentPriceListID = currentPriceListID
        self.onPriceListChange = onPriceListChange
        self.comboGroups = comboGroups
        self.comboOptions = comboOptions
        self.sentLines = sentLines
        self.onSend = onSend
    }

    /// Il tetto di unità per riga, uguale per il bottone `+` e per il campo di
    /// testo: due limiti diversi sullo stesso valore confondono e basta.
    static let maxQuantitaPerRiga = 99

    private var pendingQuantity: Int {
        draft.pendingSubmissionQuantity(for: tableId)
    }

    public var body: some View {
        Group {
            if horizontalSizeClass == .compact, verticalSizeClass == .compact {
                lowLayout
            } else if horizontalSizeClass == .compact {
                compactLayout
            } else {
                regularLayout
            }
        }
        .navigationTitle(String(localized: "Tavolo \(tableName)", bundle: .module))
        .toolbar {
            // Il picker compare solo se il locale ha davvero dei listini: dove
            // il prezzo è uno solo, un controllo in più è rumore.
            if !priceLists.isEmpty {
                ToolbarItem(placement: .secondaryAction) {
                    Picker(String(localized: "Listino", bundle: .module),
                           selection: Binding(get: { currentPriceListID },
                                              set: { onPriceListChange($0) })) {
                        Text("Prezzi di menù", bundle: .module).tag(UUID?.none)
                        ForEach(priceLists) { listino in
                            Text(listino.name).tag(UUID?.some(listino.id))
                        }
                    }
                    .disabled(isSending)
                }
            }
        }
        .navigationBarBackButtonHidden(isSending)
        .interactiveDismissDisabled(isSending)
        .onAppear { reconcileCategorySelection(for: categories) }
        .onChange(of: categories) { _, categories in
            reconcileCategorySelection(for: categories)
        }
        .sheet(isPresented: $isShowingDraftSummary) {
            NavigationStack {
                summaryContent
                    .navigationTitle(String(localized: "Comanda", bundle: .module))
            }
            .interactiveDismissDisabled(isSending)
        }
        .sheet(item: $configuringItem) { item in
            let gruppi = comboGroups.filter { $0.menuItemId == item.id }
                .sorted { $0.sort < $1.sort }
            DishConfigurationView(
                item: item, isSending: isSending,
                gruppi: gruppi,
                opzioni: comboOptions.filter { opzione in
                    gruppi.contains { $0.id == opzione.groupId }
                },
                piatti: items
            ) {
                quantity, variants, note, course, scelte, supplemento in
                let added = draft.add(item, quantity: quantity, variants: variants,
                                      note: note, course: course,
                                      choices: scelte, deltaCents: supplemento)
                rejectedLineWarning = added
                    ? nil
                    : "\(item.name) non aggiunto: quantità, prezzo o scelte non validi."
            }
        }
    }

    private var regularLayout: some View {
        HStack(spacing: 0) {
            categoryColumn.frame(width: 200)
            Divider()
            dishGrid.frame(maxWidth: .infinity)
            Divider()
            summaryColumn.frame(width: 320)
        }
    }

    private var compactLayout: some View {
        VStack(spacing: 0) {
            compactCategoryPicker
            Divider()
            dishGrid
        }
        .safeAreaInset(edge: .bottom) {
            compactDraftSummaryButton
        }
    }

    /// L'iPhone in orizzontale: categorie di fianco ai piatti e pulsante nella
    /// barra. Sopra e sotto, con gli avvisi aperti, ai piatti restava una striscia.
    private var lowLayout: some View {
        HStack(spacing: 0) {
            categoryColumn.frame(width: 240)
            Divider()
            dishGrid.frame(maxWidth: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { barDraftSummaryButton }
        }
    }

    private var categoryColumn: some View {
        List(categories, selection: $selectedCategoryID) { category in
            Text(category.name).font(.title3).tag(category.id)
        }
    }

    private var compactCategoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(categories) { category in
                    Button(category.name) { selectedCategoryID = category.id }
                        .buttonStyle(.bordered)
                        .tint(selectedCategoryID == category.id ? .accentColor : .secondary)
                        .accessibilityAddTraits(
                            selectedCategoryID == category.id ? .isSelected : []
                        )
                }
            }
            .padding()
        }
    }

    private var dishGrid: some View {
        MenuDishGrid(items: items, selectedCategoryID: selectedCategoryID,
                     isSending: isSending, configuringItem: $configuringItem)
    }

    private var summaryColumn: some View {
        summaryContent
    }

    private var titoloCorrezione: String {
        switch editing?.kind {
        case .quantita: String(localized: "Quantità", bundle: .module)
        case .prezzo: String(localized: "Prezzo concordato", bundle: .module)
        case .nome: String(localized: "Nome del piatto", bundle: .module)
        case nil: ""
        }
    }

    /// Applica la correzione digitata. Un testo che non si legge non fa niente:
    /// meglio non cambiare che cambiare in un modo che il cameriere non voleva.
    private func applica(_ edit: LineEdit) {
        let testo = editText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch edit.kind {
        case .quantita:
            // Stesso tetto del bottone `+`, e niente zero o negativi: per
            // togliere una riga c'è lo swipe, che almeno si vede.
            guard let q = Int(testo), q > 0, q <= Self.maxQuantitaPerRiga else { return }
            draft.changeQuantity(edit.id, to: q)
        case .prezzo:
            // Vuoto significa «torna a listino», non «regalalo».
            guard !testo.isEmpty else {
                draft.setPriceOverride(edit.id, cents: nil)
                return
            }
            guard let importo = Money(euroText: testo) else { return }
            draft.setPriceOverride(edit.id, cents: importo.cents)
        case .nome:
            draft.setNameOverride(edit.id, name: testo)
        }
    }

    private func menoUno(_ line: OrderDraft.DraftLine) -> some View {
        Button { draft.changeQuantity(line.id, to: line.quantity - 1) } label: {
            Image(systemName: "minus.circle")
                .frame(minWidth: EMTheme.tapTargetMinHeight,
                       minHeight: EMTheme.tapTargetMinHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!OrderTakingViewState.allowsDraftInteraction(
            isSending: isSending
        ))
        .accessibilityLabel(Text("Togli uno", bundle: .module))
    }

    private func piuUno(_ line: OrderDraft.DraftLine) -> some View {
        Button { draft.changeQuantity(line.id, to: line.quantity + 1) } label: {
            Image(systemName: "plus.circle")
                .frame(minWidth: EMTheme.tapTargetMinHeight,
                       minHeight: EMTheme.tapTargetMinHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(
            line.quantity >= Self.maxQuantitaPerRiga
                || !OrderTakingViewState.allowsDraftInteraction(
                    isSending: isSending
                )
        )
        .accessibilityLabel(Text("Aggiungi uno", bundle: .module))
    }

    @ViewBuilder
    private func prezzo(_ line: OrderDraft.DraftLine) -> some View {
        if line.priceOverrideCents != nil {
            // Un prezzo concordato deve vedersi: al passaggio
            // di consegne fra camerieri, un totale strano
            // senza spiegazione sembra un errore di battitura.
            Image(systemName: "pencil.circle.fill")
                .foregroundStyle(EMPalette.accento(.richiamo))
                .accessibilityLabel(Text("Prezzo concordato, non di listino", bundle: .module))
        }
        EMMoneyText(cents: line.total.cents)
    }

    private var summaryContent: some View {
        VStack(spacing: 0) {
            List {
                ForEach(draft.items) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(line.quantity) × \(line.effectiveName)")
                            Spacer()
                            prezzo(line)
                        }
                        // Sempre sotto il nome, mai ai lati: chi tocca «+» più volte
                        // deve ritrovarlo nello stesso punto quando la riga si allunga.
                        HStack {
                            menoUno(line)
                            piuUno(line)
                        }
                        ForEach(line.variants, id: \.self) { variant in
                            Text("  \(variant.name)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let note = line.note {
                            Text("  \(note)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("portata \(line.course)", bundle: .module)
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                    .swipeActions {
                        Button(String(localized: "Togli", bundle: .module), role: .destructive) { draft.remove(line.id) }
                            .disabled(!OrderTakingViewState.allowsDraftInteraction(
                                isSending: isSending
                            ))
                    }
                    .contextMenu {
                        if OrderTakingViewState.allowsDraftInteraction(isSending: isSending) {
                            Button {
                                editText = "\(line.quantity)"
                                editing = LineEdit(id: line.id, kind: .quantita)
                            } label: { Label(String(localized: "Quantità…", bundle: .module), systemImage: "number") }
                            if canSetPrice {
                                Button {
                                    editText = ""
                                    editing = LineEdit(id: line.id, kind: .prezzo)
                                } label: { Label(String(localized: "Prezzo…", bundle: .module), systemImage: "eurosign") }
                            }
                            Button {
                                editText = line.effectiveName
                                editing = LineEdit(id: line.id, kind: .nome)
                            } label: { Label(String(localized: "Rinomina…", bundle: .module), systemImage: "pencil") }
                            if line.priceOverrideCents != nil {
                                Button {
                                    draft.setPriceOverride(line.id, cents: nil)
                                } label: { Label(String(localized: "Torna a listino", bundle: .module), systemImage: "arrow.uturn.backward") }
                            }
                        }
                    }
                }
                alreadySent
            }

            HStack {
                Text("Totale", bundle: .module).font(.headline)
                Spacer()
                EMMoneyText(cents: draft.total.cents, stile: .totale)
            }
            .padding(.horizontal)
            .alert(
                titoloCorrezione,
                isPresented: Binding(
                    get: { editing != nil },
                    set: { if !$0 { editing = nil } }
                ),
                presenting: editing
            ) { edit in
                // `keyboardType` non esiste su macOS, e i pacchetti compilano
                // anche per l'host quando girano i test.
                #if os(iOS)
                TextField(titoloCorrezione, text: $editText)
                    .keyboardType(edit.kind == .nome ? .default : .numbersAndPunctuation)
                #else
                TextField(titoloCorrezione, text: $editText)
                #endif
                Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
                Button(String(localized: "Salva", bundle: .module)) { applica(edit) }
            } message: { edit in
                if edit.kind == .prezzo {
                    Text("Il prezzo in euro, per unità. Vuoto torna a listino.", bundle: .module)
                }
            }

            if let rejectedLineWarning {
                EMNotice(EMNoticeState(.avviso, rejectedLineWarning))
                    .padding(.horizontal)
            }

            if pendingQuantity > 0 {
                EMNotice(EMNoticeState(.avviso,
                    OrderTakingViewState.pendingSubmissionNotice(pendingQuantity)))
                    .padding(.horizontal)
                    .accessibilityIdentifier("pendingSubmissionNotice")
            }

            if isSending {
                ProgressView(OrderTakingViewState.sendingAnnouncement).padding()
            } else {
                EMButton(pendingQuantity > 0 ? "Reinvia comanda" : "Invia comanda",
                         action: onSend)
                    .disabled(!draft.hasSomethingToSend(for: tableId))
                    .padding()
            }
        }
    }

    @ViewBuilder
    private var alreadySent: some View {
        let sent = OrderTakingViewState.sentLines(sentLines)
        if !sent.isEmpty {
            Section {
                ForEach(sent) { entry in
                    let progress = OrderTakingViewState.progress(of: entry.line)
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(entry.line.quantity) × \(entry.line.itemName)")
                            ForEach(entry.choices) { choice in
                                Text("  \(choice.itemName)").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(entry.line.variants, id: \.self) { variant in
                                Text("  \(variant.name)").font(.caption).foregroundStyle(.secondary)
                            }
                            if let note = entry.line.note {
                                Text("  \(note)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        EMStatusBadge(progress, size: .riga)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(Text(progress.label))
                }
            } header: {
                Text("Già inviate", bundle: .module)
            }
        }
    }

    private var compactDraftSummaryButton: some View {
        Button { isShowingDraftSummary = true } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text("Comanda", bundle: .module)
                    Text("\(draft.items.count) righe", bundle: .module)
                        .font(.caption)
                    if !sentLines.isEmpty {
                        Text("\(OrderTakingViewState.sentLines(sentLines).count) già inviate",
                             bundle: .module)
                            .font(.caption)
                    }
                }
                Spacer()
                if isSending {
                    ProgressView()
                    Text(OrderTakingViewState.sendingAnnouncement)
                        .font(.caption)
                } else {
                    EMMoneyText(cents: draft.total.cents, stile: .totale)
                }
                Image(systemName: "cart")
            }
            .padding()
        }
        .buttonStyle(.borderedProminent)
        .disabled(!OrderTakingViewState.allowsDraftInteraction(isSending: isSending))
        .padding([.horizontal, .top])
        .accessibilityLabel(draftSummaryLabel)
        .accessibilityValue(draftSummaryValue)
    }

    /// Lo stesso pulsante, alto quanto la barra.
    private var barDraftSummaryButton: some View {
        Button { isShowingDraftSummary = true } label: {
            HStack(spacing: 8) {
                Text("Comanda", bundle: .module)
                if isSending {
                    ProgressView()
                } else {
                    EMMoneyText(cents: draft.total.cents)
                }
            }
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(.borderedProminent)
        .disabled(!OrderTakingViewState.allowsDraftInteraction(isSending: isSending))
        .accessibilityLabel(draftSummaryLabel)
        .accessibilityValue(draftSummaryValue)
    }

    private var draftSummaryLabel: String {
        isSending ? OrderTakingViewState.sendingAnnouncement : "Apri comanda"
    }

    private var draftSummaryValue: String {
        guard !isSending else { return OrderTakingViewState.sendingAnnouncement }
        let righe = draft.items.count == 1 ? "1 riga" : "\(draft.items.count) righe"
        return "\(righe), totale \(draft.total.formatted())"
    }

    private func reconcileCategorySelection(for categories: [MenuCategory]) {
        selectedCategoryID = OrderTakingViewState.reconciledCategorySelection(
            selectedCategoryID, categories: categories
        )
    }
}

#if DEBUG
@MainActor
private func previewDraft(filled: Bool) -> OrderDraft {
    let draft = OrderDraft()
    if filled {
        _ = draft.add(.previewWithVariants, quantity: 2)
        _ = draft.add(MenuItem.previewList[1], quantity: 1,
                      variants: [.init(name: "Porzione doppia", priceDeltaCents: 500)])
    }
    return draft
}

@MainActor
private func previewOrder(draft: OrderDraft, isSending: Bool) -> some View {
    NavigationStack {
        OrderTakingView(
            tableId: UUID(), tableName: "12",
            categories: MenuCategory.previewList, items: MenuItem.previewList,
            draft: draft, isSending: isSending) {}
    }
}

#Preview("Comanda vuota") {
    previewOrder(draft: previewDraft(filled: false), isSending: false)
}

#Preview("Comanda con righe") {
    previewOrder(draft: previewDraft(filled: true), isSending: false)
}

// In invio: tasti bloccati, ProgressView, niente back. Lo stato in cui è più
// facile fare danni toccando lo schermo per sbaglio.
#Preview("Invio in corso") {
    previewOrder(draft: previewDraft(filled: true), isSending: true)
}

// Su iPad la vista passa al layout a 3 colonne: la size class regular lo forza
// senza dover scegliere un device nel canvas.
#Preview("iPad — 3 colonne") {
    previewOrder(draft: previewDraft(filled: true), isSending: false)
        .environment(\.horizontalSizeClass, .regular)
}

#Preview("Scheda piatto — con varianti") {
    DishConfigurationView(item: .previewWithVariants, isSending: false,
                          gruppi: [], opzioni: [], piatti: []) { _, _, _, _, _, _ in }
}

#Preview("Scheda piatto — senza varianti") {
    DishConfigurationView(item: .previewPlain, isSending: false,
                          gruppi: [], opzioni: [], piatti: []) { _, _, _, _, _, _ in }
}

#Preview("Scheda piatto — cottura obbligatoria") {
    DishConfigurationView(item: .previewWithRequiredChoice, isSending: false,
                          gruppi: [], opzioni: [], piatti: []) { _, _, _, _, _, _ in }
}
#endif
