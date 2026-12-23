import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// Il listino: categorie e piatti col prezzo e lo stato esaurito, e da qui si
/// modificano.
///
/// Toccare un piatto apre la sua scheda (``MenuEditorView``); il `+` in toolbar
/// ne crea uno nuovo; lo swipe lo segna esaurito o di nuovo disponibile. La
/// scrittura passa dalla policy admin, quindi la sezione vive nel ruolo admin:
/// da un'altra postazione il server rifiuta e la scheda lo dice.
struct MenuListView: View {
    let menu: any MenuAdminData
    let tables: any FloorAdminData
    let recipes: any RecipeData
    let preconto: any PrecontoData
    @State private var daStampare: ElencoAllergeni?
    @State private var stampaImpossibile = false
    @State private var model: MenuListModel

    init(menu: any MenuAdminData, tables: any FloorAdminData, recipes: any RecipeData,
         preconto: any PrecontoData,
         categories: [MenuCategory] = [], items: [MenuItem] = []) {
        self.menu = menu
        self.tables = tables
        self.recipes = recipes
        self.preconto = preconto
        _model = State(wrappedValue: MenuListModel(menu: menu))
    }

    var body: some View {
        List {
            ForEach(model.categorie) { category in
                Section(category.name) {
                    ForEach(model.piatti(di: category)) { item in
                        NavigationLink {
                            MenuEditorView(menu: menu, recipes: recipes, item: item, tuttiIPiatti: model.piatti,
                                           categories: model.categorie) {
                                Task { await model.carica() }
                            }
                        } label: {
                            riga(item)
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                Task { await model.inverti(esaurito: item) }
                            } label: {
                                item.isSoldOut
                                    ? Label("Disponibile", systemImage: "checkmark.circle")
                                    : Label("Esaurito", systemImage: "xmark.circle")
                            }
                            .tint(item.isSoldOut
                                  ? AnyShapeStyle(EMPalette.accento(.quiete))
                                  : AnyShapeStyle(EMPalette.accento(.attesa)))
                        }
                    }
                }
            }
        }
        .overlay {
            if model.categorie.isEmpty {
                ContentUnavailableView("Menù vuoto", systemImage: "fork.knife")
            }
        }
        .navigationTitle("Menù")
        // Toolbar personalizzabile: su iPad si tiene premuto per riordinare o
        // nascondere gli item. Adatta all'admin che sfoglia il listino; nelle
        // postazioni a flusso fisso (cassa, sala) si preferisce la toolbar fissa.
        .toolbar(id: "menu-actions") {
            ToolbarItem(id: "coperto", placement: .secondaryAction) {
                // Il coperto è un prezzo, e si tocca da dove si toccano i prezzi.
                NavigationLink {
                    CopertoSaleView(floor: tables)
                } label: {
                    Label(String(localized: "Coperto", bundle: .main),
                          systemImage: "person.2.badge.gearshape")
                }
            }
            // La sala e le categorie sono anagrafiche del locale, e stanno
            // accanto al coperto per la stessa ragione: e' da qui che l'admin
            // configura com'e' fatto il posto in cui lavora.
            ToolbarItem(id: "sale", placement: .secondaryAction) {
                NavigationLink {
                    SalaEditorView(tables: tables)
                } label: {
                    Label("Sale e tavoli", systemImage: "square.grid.2x2")
                }
            }
            ToolbarItem(id: "categorie", placement: .secondaryAction) {
                NavigationLink {
                    CategorieView(menu: menu)
                } label: {
                    Label("Categorie", systemImage: "square.stack")
                }
            }
            ToolbarItem(id: "listini", placement: .secondaryAction) {
                // Stessa ragione del coperto: un listino è un prezzo, e i prezzi
                // si toccano da qui.
                NavigationLink {
                    ListiniView(menu: menu)
                } label: {
                    Label(String(localized: "Listini", bundle: .main),
                          systemImage: "eurosign.arrow.circlepath")
                }
            }
            ToolbarItem(id: "allergeni", placement: .secondaryAction) {
                Button("Elenco allergeni", systemImage: "allergens") {
                    Task { await preparaAllergeni() }
                }
                .disabled(model.piatti.isEmpty)
            }
            ToolbarItem(id: "new", placement: .primaryAction) {
                // Senza categorie non c'è dove metterlo: prima si crea la categoria.
                NavigationLink {
                    MenuEditorView(menu: menu, recipes: recipes, item: nil, tuttiIPiatti: model.piatti,
                                   categories: model.categorie) {
                        Task { await model.carica() }
                    }
                } label: {
                    Label("Nuovo piatto", systemImage: "plus")
                }
                .disabled(model.categorie.isEmpty)
            }
            ToolbarItem(id: "refresh", placement: .primaryAction) {
                Button("Aggiorna", systemImage: "arrow.clockwise") { Task { await model.carica() } }
                    .disabled(model.caricamento)
            }
            ToolbarItem(id: "sold-out", placement: .primaryAction) {
                Button("Solo esauriti",
                       systemImage: model.soloEsauriti ? "line.3.horizontal.decrease.circle.fill"
                                                       : "line.3.horizontal.decrease.circle") {
                    model.soloEsauriti.toggle()
                }
            }
        }
        .task { await model.carica() }
        // Un piatto senza allergeni può non averne, o può non averli scritti
        // nessuno: prima di appenderlo in sala lo decide chi conosce la cucina.
        .confirmationDialog(
            "Elenco allergeni", isPresented: Binding { daStampare != nil } set: { if !$0 { daStampare = nil } },
            titleVisibility: .visible, presenting: daStampare
        ) { elenco in
            Button("Stampa") { stampaImpossibile = !elenco.stampa() }
        } message: { elenco in
            Text(elenco.avviso)
        }
        .alert("Da questo dispositivo non si può stampare", isPresented: $stampaImpossibile) {
            Button("OK", role: .cancel) {}
        }
    }

    private func preparaAllergeni() async {
        let elenco = ElencoAllergeni(
            categorie: model.categorie, piatti: model.piatti,
            locale: (try? await preconto.impostazioni())?.name ?? "")
        if elenco.senzaIndicazioni.isEmpty {
            stampaImpossibile = !elenco.stampa()
        } else {
            daStampare = elenco
        }
    }

    private func riga(_ item: MenuItem) -> some View {
        HStack {
            Text(item.name)
            if item.isSoldOut {
                EMStatusBadge(EMStatus(role: .urgenza, symbol: "xmark.octagon",
                                       label: String(localized: "Esaurito oggi")),
                              size: .compatto)
            }
            Spacer()
            EMMoneyText(cents: item.priceCents)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

#if DEBUG
#Preview("Menù") {
    NavigationStack {
        MenuListView(menu: AppData.preview.menuAdmin, tables: AppData.preview.floor,
                     recipes: AppData.preview.recipes,
                     preconto: AppData.preview.preconto,
                     categories: MenuCategory.previewList,
                     items: MenuItem.previewList)
    }
}
#endif
