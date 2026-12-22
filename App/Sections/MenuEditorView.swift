import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La scheda di un piatto: nome, prezzo, IVA, categoria, reparto, varianti, allergeni.
///
/// È la vista che rende il locale autonomo: fino a qui cambiare un prezzo voleva
/// dire una `update` in SQL. Scrive su `menu_items` con la policy
/// `admin_write_items`, quindi vive solo nella sezione ``RoleSection/menu`` del
/// ruolo admin; da un'altra postazione il server risponde `42501` e il
/// salvataggio si ferma qui dentro con un avviso, senza chiudere la scheda.
///
/// La validazione è una funzione statica pura (``validate(_:)``), così è
/// testabile senza montare la view.
struct MenuEditorView: View {
    /// Le aliquote IVA offerte dal picker, **in percentuale**.
    ///
    /// `menu_items.vat_rate` è `numeric(4,2)` e contiene la percentuale
    /// (`10.00`), non la frazione (`0.10`); `fiscalDepartment(forVat:)` di
    /// `EMCheckout` si aspetta lo stesso formato e con le frazioni cadrebbe
    /// sul default, stampando ogni piatto sul reparto 22%. È lo stesso ceppo di
    /// bug fiscale già pagato dal Piano 5: `MenuEditorTests` lo tiene chiuso.
    nonisolated static let aliquoteIVA: [Double] = [4, 10, 22]

    /// I centesimi interi corrispondenti a un importo digitato in euro.
    ///
    /// L'importo in euro da mostrare per un prezzo conservato in centesimi.
    /// - Parameter centesimi: Il prezzo dal modello.
    /// - Returns: Lo stesso importo in euro, esatto.
    nonisolated static func euro(daCentesimi centesimi: Int) -> Decimal {
        Decimal(centesimi) / 100
    }

    let menu: any MenuAdminData
    /// Il magazzino serve alla ricetta del piatto, non al piatto.
    let recipes: any RecipeData
    let categories: [MenuCategory]
    /// Tutti i piatti, per scegliere le opzioni di un menù composto. Li ha già
    /// caricati la lista: rileggerli qui sarebbe una query in più per niente.
    let tuttiIPiatti: [MenuItem]
    let onSaved: () -> Void
    /// `false` per un piatto che non esiste ancora: niente titolo e niente
    /// pulsante «Elimina» finché non è stato salvato almeno una volta.
    private let esistente: Bool

    @State private var model: MenuEditorModel
    @State private var chiedeConfermaEliminazione = false
    @State private var chiedeNomeGruppo = false
    @State private var nomeGruppo = ""
    /// Il gruppo che l'alert rinomina; `nil` se ne sta creando uno.
    @State private var gruppoDaRinominare: String?
    @Environment(\.dismiss) private var dismiss

    /// Apre la scheda di un piatto esistente, o quella di un piatto nuovo.
    /// - Parameters:
    ///   - menu: Il catalogo del menù su cui scrivere.
    ///   - recipes: Il magazzino da cui la ricetta prende prodotti e costi.
    ///   - item: Il piatto da modificare; `nil` per crearne uno.
    ///   - categories: Le categorie fra cui scegliere.
    ///   - onSaved: Chiamata dopo un salvataggio riuscito, per ricaricare l'elenco.
    init(menu: any MenuAdminData, recipes: any RecipeData, item: MenuItem?,
         tuttiIPiatti: [MenuItem] = [],
         categories: [MenuCategory], onSaved: @escaping () -> Void) {
        self.menu = menu
        self.recipes = recipes
        self.tuttiIPiatti = tuttiIPiatti
        self.categories = categories
        self.onSaved = onSaved
        self.esistente = item != nil
        _model = State(wrappedValue: MenuEditorModel(
            menu: menu,
            draft: item.map { MenuItemInput(from: $0) }
            // Piatto nuovo: la prima categoria è solo un default modificabile
            // col picker. Il reparto decide la stampante di comanda.
            ?? MenuItemInput(id: nil, categoryId: categories.first?.id ?? UUID(),
                             name: "", priceCents: 0, vatRate: 10, department: "cucina",
                             variants: [], allergens: [], sort: 0)))
    }

    var body: some View {
        Form {
            sezionePiatto
            sezioneVarianti
            sezioneGruppi
            sezioneAllergeni
            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
            // La composizione ha bisogno di un piatto che esista già: le opzioni
            // puntano al suo identificativo.
            if esistente, let id = model.draft.id {
                Section {
                    NavigationLink {
                        ComboEditorView(
                            menu: menu,
                            item: MenuItem(id: id, categoryId: model.draft.categoryId,
                                           name: model.draft.name, priceCents: model.draft.priceCents,
                                           vatRate: model.draft.vatRate, department: model.draft.department,
                                           variants: model.draft.variants, allergens: model.draft.allergens,
                                           soldOut: false, sort: model.draft.sort,
                                           variantGroups: model.draft.variantGroups),
                            piatti: tuttiIPiatti)
                    } label: {
                        Label("Composizione", systemImage: "square.stack.3d.up")
                    }
                } footer: {
                    Text("Per i menù di lavoro, le formule e i piatti da comporre: gruppi di scelta con un minimo e un massimo.")
                }
                Section {
                    NavigationLink {
                        RicettaView(
                            recipes: recipes,
                            item: MenuItem(id: id, categoryId: model.draft.categoryId,
                                           name: model.draft.name, priceCents: model.draft.priceCents,
                                           vatRate: model.draft.vatRate, department: model.draft.department,
                                           variants: model.draft.variants, allergens: model.draft.allergens,
                                           soldOut: false, sort: model.draft.sort,
                                           variantGroups: model.draft.variantGroups))
                    } label: {
                        Label("Ricetta e costo", systemImage: "list.bullet.clipboard")
                    }
                } footer: {
                    Text("Quali prodotti consuma il piatto, e quanto. Con la ricetta il magazzino si scarica da sé quando la comanda parte; senza, venderlo non muove niente.")
                }
            }
            if esistente {
                Section {
                    Button(role: .destructive) { chiedeConfermaEliminazione = true } label: {
                        Label("Elimina piatto", systemImage: "trash")
                    }
                    .disabled(model.inCorso)
                }
            }
        }
        .navigationTitle(esistente ? model.draft.name : String(localized: "Nuovo piatto"))
        .navigationBarTitleDisplayMode(.inline)
        // Il piatto è stato scritto: l'elenco si rilegge e la scheda si chiude.
        // Il modello lo dice, non lo fa: chiudere una schermata non è una
        // decisione sul menù.
        .onChange(of: model.chiusa) { _, chiusa in
            guard chiusa else { return }
            onSaved()
            dismiss()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") { Task { await model.salva() } }
                    .disabled(model.inCorso)
            }
        }
        .confirmationDialog("Eliminare il piatto?", isPresented: $chiedeConfermaEliminazione) {
            Button("Elimina", role: .destructive) { Task { await model.elimina() } }
        } message: {
            // Le due cascate vanno dette: `recipe_items` ed `external_menu_map`
            // hanno ON DELETE CASCADE, quindi con il piatto se ne vanno in
            // silenzio la sua distinta base e la sua mappatura verso i portali
            // di delivery. Chi cancella deve saperlo prima, non scoprirlo quando
            // il magazzino smette di scaricare o un ordine dal portale non entra.
            Text("""
                Se il piatto è già stato ordinato non si può eliminare: segnalo esaurito.
                Altrimenti se ne vanno con lui anche la sua ricetta di magazzino \
                e la sua mappatura verso i portali di delivery.
                """)
        }
    }

    private var sezionePiatto: some View {
        Section("Piatto") {
            TextField("Nome", text: $model.draft.name)
            LabeledContent("Prezzo") {
                // L'utente digita euro, il modello conserva centesimi interi.
                TextField("Prezzo", value: prezzoInEuro, format: .currency(code: "EUR"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
            }
            Picker("IVA", selection: $model.draft.vatRate) {
                ForEach(Self.aliquoteIVA, id: \.self) { aliquota in
                    Text(verbatim: "\(Int(aliquota))%").tag(aliquota)
                }
            }
            Picker("Categoria", selection: $model.draft.categoryId) {
                ForEach(categories) { Text($0.name).tag($0.id) }
            }
            TextField("Reparto", text: $model.draft.department)
                .textInputAutocapitalization(.never)
        }
    }

    private var sezioneVarianti: some View {
        Section("Varianti") {
            // `MenuItem.Variant` ha campi `let`: il binding ricostruisce il
            // valore invece di mutarlo sul posto.
            ForEach(model.draft.variants.indices, id: \.self) { i in
                VStack(alignment: .leading) {
                    HStack {
                        TextField("Nome", text: Binding(
                            get: { model.draft.variants[i].name },
                            set: { cambiaVariante(i, nome: $0) }))
                        TextField("Differenza", value: Binding(
                            get: { Self.euro(daCentesimi: model.draft.variants[i].priceDeltaCents) },
                            set: { cambiaVariante(i, differenza: Money(euro: $0).cents) }),
                            format: .currency(code: "EUR"))
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .labelsHidden()
                    }
                    if !model.draft.variantGroups.isEmpty {
                        Picker("Gruppo", selection: Binding(
                            get: { model.draft.variants[i].group },
                            set: { cambiaVariante(i, gruppo: $0) })) {
                            Text("Libera").tag(String?.none)
                            ForEach(model.draft.variantGroups) { gruppo in
                                Text(gruppo.name).tag(String?.some(gruppo.name))
                            }
                        }
                    }
                }
            }
            .onDelete { model.draft.variants.remove(atOffsets: $0) }
            Button("Aggiungi variante", systemImage: "plus") {
                model.draft.variants.append(.init(name: "", priceDeltaCents: 0))
            }
        }
    }

    private func cambiaVariante(_ i: Int, nome: String? = nil, differenza: Int? = nil) {
        let variante = model.draft.variants[i]
        model.draft.variants[i] = .init(
            name: nome ?? variante.name,
            priceDeltaCents: differenza ?? variante.priceDeltaCents, group: variante.group)
    }

    private func cambiaVariante(_ i: Int, gruppo: String?) {
        let variante = model.draft.variants[i]
        model.draft.variants[i] = .init(
            name: variante.name, priceDeltaCents: variante.priceDeltaCents, group: gruppo)
    }

    private var sezioneGruppi: some View {
        Section {
            ForEach($model.draft.variantGroups) { $gruppo in
                VStack(alignment: .leading) {
                    HStack {
                        Text(gruppo.name).font(.headline)
                        Spacer()
                        Button("Rinomina", systemImage: "pencil") {
                            nomeGruppo = gruppo.name
                            gruppoDaRinominare = gruppo.name
                            chiedeNomeGruppo = true
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Rinomina \(gruppo.name)")
                    }
                    Stepper("Minimo: \(gruppo.minChoices)",
                            value: $gruppo.minChoices, in: 0...gruppo.maxChoices)
                    Stepper("Massimo: \(gruppo.maxChoices)",
                            value: $gruppo.maxChoices,
                            in: max(1, gruppo.minChoices)...max(10, gruppo.maxChoices))
                }
            }
            .onDelete { indici in
                for nome in indici.map({ model.draft.variantGroups[$0].name }) {
                    model.eliminaGruppo(nome)
                }
            }
            Button("Aggiungi gruppo", systemImage: "plus") {
                nomeGruppo = ""
                gruppoDaRinominare = nil
                chiedeNomeGruppo = true
            }
        } header: {
            Text("Scelte obbligatorie")
        } footer: {
            Text("Con minimo 1 e massimo 1 la sala deve sceglierne una, per esempio la cottura: senza, il piatto non si aggiunge alla comanda.")
        }
        .alert("Nome del gruppo", isPresented: $chiedeNomeGruppo) {
            TextField("Cottura", text: $nomeGruppo)
            Button("Annulla", role: .cancel) {}
            Button("Salva") {
                if let vecchio = gruppoDaRinominare {
                    model.rinominaGruppo(vecchio, in: nomeGruppo)
                } else {
                    model.aggiungiGruppo(nomeGruppo)
                }
            }
        }
    }

    private var sezioneAllergeni: some View {
        Section("Allergeni") {
            // Le 14 etichette di legge sono già localizzate in EMCore.
            ForEach(Allergen.allCases) { allergene in
                Toggle(allergene.label, isOn: Binding(
                    get: { model.draft.allergens.contains(allergene) },
                    set: { acceso in
                        if acceso {
                            if !model.draft.allergens.contains(allergene) {
                                model.draft.allergens.append(allergene)
                            }
                        } else {
                            model.draft.allergens.removeAll { $0 == allergene }
                        }
                    }))
            }
        }
    }

    private var prezzoInEuro: Binding<Decimal> {
        Binding(get: { Self.euro(daCentesimi: model.draft.priceCents) },
                set: { model.draft.priceCents = Money(euro: $0).cents })
    }
}

#if DEBUG
#Preview("Piatto esistente") {
    NavigationStack {
        MenuEditorView(menu: AppData.preview.menuAdmin,
                       recipes: AppData.preview.recipes,
                       item: MenuItem.previewWithVariants,
                       tuttiIPiatti: MenuItem.previewList,
                       categories: MenuCategory.previewList,
                       onSaved: {})
    }
}

#Preview("Piatto nuovo") {
    NavigationStack {
        MenuEditorView(menu: AppData.preview.menuAdmin,
                       recipes: AppData.preview.recipes,
                       item: nil,
                       tuttiIPiatti: MenuItem.previewList,
                       categories: MenuCategory.previewList,
                       onSaved: {})
    }
}
#endif
