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
    @State private var categories: [MenuCategory] = []
    @State private var items: [MenuItem] = []
    @State private var loading = false
    @State private var showOnlySoldOut = false

    init(menu: any MenuAdminData, tables: any FloorAdminData, recipes: any RecipeData,
         categories: [MenuCategory] = [], items: [MenuItem] = []) {
        self.menu = menu
        self.tables = tables
        self.recipes = recipes
        _categories = State(initialValue: categories)
        _items = State(initialValue: items)
    }

    var body: some View {
        List {
            ForEach(categories) { category in
                Section(category.name) {
                    ForEach(items(in: category)) { item in
                        NavigationLink {
                            MenuEditorView(menu: menu, recipes: recipes, item: item, tuttiIPiatti: items,
                                           categories: categories) {
                                Task { await load() }
                            }
                        } label: {
                            riga(item)
                        }
                        .swipeActions(edge: .leading) {
                            Button {
                                Task { await toggleSoldOut(item) }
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
            if categories.isEmpty {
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
            ToolbarItem(id: "new", placement: .primaryAction) {
                // Senza categorie non c'è dove metterlo: prima si crea la categoria.
                NavigationLink {
                    MenuEditorView(menu: menu, recipes: recipes, item: nil, tuttiIPiatti: items,
                                   categories: categories) {
                        Task { await load() }
                    }
                } label: {
                    Label("Nuovo piatto", systemImage: "plus")
                }
                .disabled(categories.isEmpty)
            }
            ToolbarItem(id: "refresh", placement: .primaryAction) {
                Button("Aggiorna", systemImage: "arrow.clockwise") { Task { await load() } }
                    .disabled(loading)
            }
            ToolbarItem(id: "sold-out", placement: .primaryAction) {
                Button("Solo esauriti",
                       systemImage: showOnlySoldOut ? "line.3.horizontal.decrease.circle.fill"
                                                    : "line.3.horizontal.decrease.circle") {
                    showOnlySoldOut.toggle()
                }
            }
        }
        .task { await load() }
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

    // L'esaurito è di giornata: si guarda `isSoldOut`, mai `soldOut` grezzo,
    // così un piatto finito ieri non resta filtrato via stamattina.
    private func items(in category: MenuCategory) -> [MenuItem] {
        items.filter { $0.categoryId == category.id && (!showOnlySoldOut || $0.isSoldOut) }
    }

    private func toggleSoldOut(_ item: MenuItem) async {
        try? await menu.setSoldOut(itemID: item.id, !item.isSoldOut)
        await load()
    }

    private func load() async {
        loading = true; defer { loading = false }
        // Una lettura sola: categorie e piatti arrivano coerenti fra loro,
        // e una rete che cade non lascia mezzo menù a schermo.
        guard let catalog = try? await menu.catalog() else { return }
        categories = catalog.categories
        items = catalog.items
    }
}

#if DEBUG
#Preview("Menù") {
    NavigationStack {
        MenuListView(menu: AppData.preview.menuAdmin, tables: AppData.preview.floor,
                     recipes: AppData.preview.recipes,
                     categories: MenuCategory.previewList,
                     items: MenuItem.previewList)
    }
}
#endif
