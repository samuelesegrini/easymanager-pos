import SwiftUI
import EMCore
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
    /// Perché un piatto non è salvabile.
    enum Problema: Equatable {
        case nomeMancante, prezzoNonValido, varianteSenzaNome, variantePortaSottoZero
    }

    /// Controlla un piatto prima del salvataggio.
    ///
    /// `nonisolated` per necessità, non per gusto: ``SwiftUICore/View`` è
    /// `@MainActor`, e un membro statico che ne eredita l'isolamento fa cadere
    /// il controllo dinamico dell'esecutore appena una closure interna gira
    /// fuori dal thread principale — come nei test, che non montano la view.
    /// - Parameter draft: La bozza in lavorazione.
    /// - Returns: Il ``Problema`` trovato, o `nil` se il piatto è valido.
    nonisolated static func validate(_ draft: MenuItemInput) -> Problema? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if draft.priceCents < 0 { return .prezzoNonValido }
        if draft.variants.contains(where: {
            $0.name.trimmingCharacters(in: .whitespaces).isEmpty
        }) { return .varianteSenzaNome }
        if draft.variants.contains(where: { draft.priceCents + $0.priceDeltaCents < 0 }) {
            return .variantePortaSottoZero
        }
        return nil
    }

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

    @State private var draft: MenuItemInput
    @State private var avviso: String?
    @State private var salvataggioInCorso = false
    @State private var chiedeConfermaEliminazione = false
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
        _draft = State(initialValue: item.map { MenuItemInput(from: $0) }
            // Piatto nuovo: la prima categoria è solo un default modificabile
            // col picker. Il reparto decide la stampante di comanda.
            ?? MenuItemInput(id: nil, categoryId: categories.first?.id ?? UUID(),
                             name: "", priceCents: 0, vatRate: 10, department: "cucina",
                             variants: [], allergens: [], sort: 0))
    }

    var body: some View {
        Form {
            sezionePiatto
            sezioneVarianti
            sezioneAllergeni
            if let avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
            // La composizione ha bisogno di un piatto che esista già: le opzioni
            // puntano al suo identificativo.
            if esistente, let id = draft.id {
                Section {
                    NavigationLink {
                        ComboEditorView(
                            menu: menu,
                            item: MenuItem(id: id, categoryId: draft.categoryId,
                                           name: draft.name, priceCents: draft.priceCents,
                                           vatRate: draft.vatRate, department: draft.department,
                                           variants: draft.variants, allergens: draft.allergens,
                                           soldOut: false, sort: draft.sort),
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
                            item: MenuItem(id: id, categoryId: draft.categoryId,
                                           name: draft.name, priceCents: draft.priceCents,
                                           vatRate: draft.vatRate, department: draft.department,
                                           variants: draft.variants, allergens: draft.allergens,
                                           soldOut: false, sort: draft.sort))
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
                    .disabled(salvataggioInCorso)
                }
            }
        }
        .navigationTitle(esistente ? draft.name : String(localized: "Nuovo piatto"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") { Task { await salva() } }
                    .disabled(salvataggioInCorso)
            }
        }
        .confirmationDialog("Eliminare il piatto?", isPresented: $chiedeConfermaEliminazione) {
            Button("Elimina", role: .destructive) { Task { await elimina() } }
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
            TextField("Nome", text: $draft.name)
            LabeledContent("Prezzo") {
                // L'utente digita euro, il modello conserva centesimi interi.
                TextField("Prezzo", value: prezzoInEuro, format: .currency(code: "EUR"))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
            }
            Picker("IVA", selection: $draft.vatRate) {
                ForEach(Self.aliquoteIVA, id: \.self) { aliquota in
                    Text(verbatim: "\(Int(aliquota))%").tag(aliquota)
                }
            }
            Picker("Categoria", selection: $draft.categoryId) {
                ForEach(categories) { Text($0.name).tag($0.id) }
            }
            TextField("Reparto", text: $draft.department)
                .textInputAutocapitalization(.never)
        }
    }

    private var sezioneVarianti: some View {
        Section("Varianti") {
            // `MenuItem.Variant` ha campi `let`: il binding ricostruisce il
            // valore invece di mutarlo sul posto.
            ForEach(draft.variants.indices, id: \.self) { i in
                HStack {
                    TextField("Nome", text: Binding(
                        get: { draft.variants[i].name },
                        set: { draft.variants[i] = .init(
                            name: $0, priceDeltaCents: draft.variants[i].priceDeltaCents) }))
                    TextField("Differenza", value: Binding(
                        get: { Self.euro(daCentesimi: draft.variants[i].priceDeltaCents) },
                        set: { draft.variants[i] = .init(
                            name: draft.variants[i].name,
                            priceDeltaCents: Money(euro: $0).cents) }),
                        format: .currency(code: "EUR"))
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                        .labelsHidden()
                }
            }
            .onDelete { draft.variants.remove(atOffsets: $0) }
            Button("Aggiungi variante", systemImage: "plus") {
                draft.variants.append(.init(name: "", priceDeltaCents: 0))
            }
        }
    }

    private var sezioneAllergeni: some View {
        Section("Allergeni") {
            // Le 14 etichette di legge sono già localizzate in EMCore.
            ForEach(Allergen.allCases) { allergene in
                Toggle(allergene.label, isOn: Binding(
                    get: { draft.allergens.contains(allergene) },
                    set: { acceso in
                        if acceso {
                            if !draft.allergens.contains(allergene) {
                                draft.allergens.append(allergene)
                            }
                        } else {
                            draft.allergens.removeAll { $0 == allergene }
                        }
                    }))
            }
        }
    }

    private var prezzoInEuro: Binding<Decimal> {
        Binding(get: { Self.euro(daCentesimi: draft.priceCents) },
                set: { draft.priceCents = Money(euro: $0).cents })
    }

    private func salva() async {
        if let problema = Self.validate(draft) {
            avviso = Self.messaggio(problema)
            return
        }
        avviso = nil
        salvataggioInCorso = true
        defer { salvataggioInCorso = false }
        do {
            _ = try await menu.save(draft)
            onSaved()
            dismiss()
        } catch {
            // Non si dice «prezzo non valido» quando è il server ad aver detto
            // di no: quasi sempre la postazione non è admin.
            avviso = String(localized: "Salvataggio non riuscito: solo la postazione admin può modificare il menù.")
        }
    }

    private func elimina() async {
        guard let id = draft.id else { return }
        salvataggioInCorso = true
        defer { salvataggioInCorso = false }
        do {
            try await menu.deleteItem(id: id)
            onSaved()
            dismiss()
        } catch {
            avviso = String(localized: "Il piatto compare in ordini già battuti: segnalo esaurito.")
        }
    }

    private static func messaggio(_ problema: Problema) -> String {
        switch problema {
        case .nomeMancante: String(localized: "Il piatto deve avere un nome.")
        case .prezzoNonValido: String(localized: "Prezzo non valido.")
        case .varianteSenzaNome: String(localized: "Ogni variante deve avere un nome.")
        case .variantePortaSottoZero:
            String(localized: "Una variante porta il prezzo sotto zero.")
        }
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
