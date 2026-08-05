import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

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

    static func formattedVariantDelta(_ priceDeltaCents: Int) -> String {
        let formatted = Money(cents: priceDeltaCents).formatted()
        return priceDeltaCents > 0 ? "+\(formatted)" : formatted
    }
}

/// La schermata di presa comanda per un tavolo.
///
/// Mostra le categorie e i piatti del menù e la bozza corrente, adattandosi tra
/// layout compatto e esteso. Modifica una ``OrderDraft`` e delega l'invio al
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
            if horizontalSizeClass == .compact {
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
                    : "\(item.name) non aggiunto: quantità o prezzo non validi."
            }
        }
    }

    private var regularLayout: some View {
        HStack(spacing: 0) {
            categoryColumn
            Divider()
            dishGrid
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

    private var categoryColumn: some View {
        List(categories, selection: $selectedCategoryID) { category in
            Text(category.name).font(.title3).tag(category.id)
        }
        .frame(width: 200)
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
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
                      spacing: 12) {
                ForEach(items.filter { $0.categoryId == selectedCategoryID }) { item in
                    Button { configuringItem = item } label: {
                        VStack(spacing: 4) {
                            Text(item.name).font(.headline).multilineTextAlignment(.center)
                            Text(Money(cents: item.priceCents).formatted()).font(.caption)
                            if !item.variants.isEmpty {
                                Text("\(item.variants.count) varianti", bundle: .module)
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if !item.allergens.isEmpty {
                                // Il simbolo accanto al nome: in servizio si
                                // scorre la griglia, e un'icona si prende con
                                // la coda dell'occhio prima di una parola.
                                HStack(spacing: 2) {
                                    ForEach(item.allergens) { allergene in
                                        Image(systemName: allergene.symbol)
                                            .accessibilityLabel(allergene.label)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                Text(item.allergens.map(\.label).joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 90)
                        .background(Color.secondary.opacity(item.isSoldOut ? 0.05 : 0.12))
                        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(item.isSoldOut || isSending)
                    .opacity(item.isSoldOut ? 0.4 : 1)
                }
            }
            .padding()
        }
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

    private var summaryContent: some View {
        VStack(spacing: 0) {
            List {
                ForEach(draft.items) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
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
                            Text("\(line.quantity) × \(line.effectiveName)")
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
                            Spacer()
                            if line.priceOverrideCents != nil {
                                // Un prezzo concordato deve vedersi: al passaggio
                                // di consegne fra camerieri, un totale strano
                                // senza spiegazione sembra un errore di battitura.
                                Image(systemName: "pencil.circle.fill")
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel(Text("Prezzo concordato, non di listino", bundle: .module))
                            }
                            Text(line.total.formatted())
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
            }

            HStack {
                Text("Totale", bundle: .module).font(.headline)
                Spacer()
                Text(draft.total.formatted()).font(.headline)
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
                Text(rejectedLineWarning)
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .padding(.horizontal)
            }

            if pendingQuantity > 0 {
                Text(OrderTakingViewState.pendingSubmissionNotice(pendingQuantity))
                    .font(.footnote)
                    .foregroundStyle(.orange)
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

    private var compactDraftSummaryButton: some View {
        Button { isShowingDraftSummary = true } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text("Comanda", bundle: .module)
                    Text("\(draft.items.count) righe", bundle: .module)
                        .font(.caption)
                }
                Spacer()
                if isSending {
                    ProgressView()
                    Text(OrderTakingViewState.sendingAnnouncement)
                        .font(.caption)
                } else {
                    Text(draft.total.formatted()).font(.headline)
                }
                Image(systemName: "cart")
            }
            .padding()
        }
        .buttonStyle(.borderedProminent)
        .disabled(!OrderTakingViewState.allowsDraftInteraction(isSending: isSending))
        .padding([.horizontal, .top])
        .accessibilityLabel(
            isSending ? OrderTakingViewState.sendingAnnouncement : "Apri comanda"
        )
        .accessibilityValue(
            isSending
                ? OrderTakingViewState.sendingAnnouncement
                : "\(draft.items.count) righe, totale \(draft.total.formatted())"
        )
    }

    private func reconcileCategorySelection(for categories: [MenuCategory]) {
        selectedCategoryID = OrderTakingViewState.reconciledCategorySelection(
            selectedCategoryID, categories: categories
        )
    }
}

private struct DishConfigurationView: View {
    let item: MenuItem
    let isSending: Bool
    /// I gruppi di scelta di questo piatto, se è un menù composto.
    let gruppi: [ComboGroup]
    /// Le opzioni dei gruppi, e i piatti a cui puntano per nome e prezzo.
    let opzioni: [ComboOption]
    let piatti: [MenuItem]
    let onAdd: (Int, [MenuItem.Variant], String?, Int, [ComboChoice], Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var selectedVariants: Set<MenuItem.Variant> = []
    @State private var note = ""
    @State private var course = 1
    @State private var scelte: [ComboChoice] = []

    /// Il supplemento delle scelte fatte finora.
    private var supplemento: Int {
        scelte.reduce(0) { somma, scelta in
            somma + (opzioni.first {
                $0.groupId == scelta.groupId && $0.menuItemId == scelta.menuItemId
            }?.priceDeltaCents ?? 0)
        }
    }

    /// `true` quando ogni gruppo ha almeno il minimo di scelte che pretende.
    ///
    /// Il server rifiuterebbe comunque, ma farlo scoprire dopo l'invio è un giro
    /// inutile in mezzo al servizio.
    private var composizioneCompleta: Bool {
        gruppi.allSatisfy { gruppo in
            scelte.filter { $0.groupId == gruppo.id }.count >= gruppo.minChoices
        }
    }

    private func nome(_ menuItemId: UUID) -> String {
        piatti.first { $0.id == menuItemId }?.name ?? String(localized: "piatto rimosso", bundle: .module)
    }

    /// Aggiunge o toglie una scelta rispettando la cardinalità del gruppo.
    ///
    /// Raggiunto il massimo, la scelta nuova sostituisce la più vecchia di quel
    /// gruppo: è quello che ci si aspetta da un menù a scelta singola, dove
    /// toccare un'altra opzione vuol dire cambiare idea, non sbagliare.
    private func tocca(_ opzione: ComboOption, in gruppo: ComboGroup) {
        let scelta = ComboChoice(groupId: gruppo.id, menuItemId: opzione.menuItemId)
        if let indice = scelte.firstIndex(of: scelta) {
            scelte.remove(at: indice)
            return
        }
        var delGruppo = scelte.filter { $0.groupId == gruppo.id }
        if delGruppo.count >= gruppo.maxChoices, let piuVecchia = delGruppo.first {
            scelte.removeAll { $0 == piuVecchia }
            delGruppo.removeFirst()
        }
        scelte.append(scelta)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Quantità", bundle: .module)) {
                    Stepper("\(quantity)", value: $quantity, in: 1...99)
                }
                if !item.variants.isEmpty {
                    Section(String(localized: "Varianti", bundle: .module)) {
                        ForEach(item.variants, id: \.self) { variant in
                            Toggle(isOn: Binding(
                                get: { selectedVariants.contains(variant) },
                                set: { selected in
                                    selectedVariants = OrderTakingViewState.setting(
                                        variant, selected: selected, in: selectedVariants
                                    )
                                }
                            )) {
                                HStack {
                                    Text(variant.name)
                                    Spacer()
                                    Text(OrderTakingViewState.formattedVariantDelta(
                                        variant.priceDeltaCents
                                    ))
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                ForEach(gruppi) { gruppo in
                    Section {
                        ForEach(opzioni.filter { $0.groupId == gruppo.id }) { opzione in
                            Button {
                                tocca(opzione, in: gruppo)
                            } label: {
                                HStack {
                                    Text(nome(opzione.menuItemId))
                                    Spacer()
                                    if opzione.priceDeltaCents != 0 {
                                        Text(OrderTakingViewState.formattedVariantDelta(
                                            opzione.priceDeltaCents))
                                            .foregroundStyle(.secondary)
                                    }
                                    if scelte.contains(ComboChoice(groupId: gruppo.id,
                                                                   menuItemId: opzione.menuItemId)) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text(gruppo.name)
                    } footer: {
                        Text(gruppo.regola)
                    }
                }
                Section(String(localized: "Portata", bundle: .module)) {
                    Picker(String(localized: "Portata", bundle: .module), selection: $course) {
                        Text("1ª", bundle: .module).tag(1)
                        Text("2ª", bundle: .module).tag(2)
                        Text("Dessert", bundle: .module).tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section(String(localized: "Nota", bundle: .module)) {
                    TextField("Es. ben cotta", text: $note, axis: .vertical)
                }
            }
            .disabled(!OrderTakingViewState.allowsDraftInteraction(isSending: isSending))
            .navigationTitle(item.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Annulla", bundle: .module)) { dismiss() }
                        .disabled(!OrderTakingViewState.allowsDraftInteraction(
                            isSending: isSending
                        ))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Aggiungi", bundle: .module)) {
                        let variants = item.variants.filter {
                            selectedVariants.contains($0)
                        }
                        onAdd(quantity, variants, note, course, scelte, supplemento)
                        dismiss()
                    }
                    // Un menù composto senza le scelte obbligatorie il server lo
                    // rifiuta: meglio non farlo partire che farlo tornare
                    // indietro in mezzo al servizio.
                    .disabled(!OrderTakingViewState.allowsDraftInteraction(
                        isSending: isSending
                    ) || !composizioneCompleta)
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .presentationDetents([.medium, .large])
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
#endif
