import SwiftUI
import EMCore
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
    let client: SupabaseClient
    @State private var categories: [MenuCategory] = []
    @State private var items: [MenuItem] = []
    @State private var loading = false
    @State private var showOnlySoldOut = false

    init(client: SupabaseClient, categories: [MenuCategory] = [], items: [MenuItem] = []) {
        self.client = client
        _categories = State(initialValue: categories)
        _items = State(initialValue: items)
    }

    var body: some View {
        List {
            ForEach(categories) { category in
                Section(category.name) {
                    ForEach(items(in: category)) { item in
                        NavigationLink {
                            MenuEditorView(client: client, item: item, tuttiIPiatti: items,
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
                    CopertoSaleView(client: client)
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
                    SalaEditorView(client: client)
                } label: {
                    Label("Sale e tavoli", systemImage: "square.grid.2x2")
                }
            }
            ToolbarItem(id: "categorie", placement: .secondaryAction) {
                NavigationLink {
                    CategorieView(client: client)
                } label: {
                    Label("Categorie", systemImage: "square.stack")
                }
            }
            ToolbarItem(id: "listini", placement: .secondaryAction) {
                // Stessa ragione del coperto: un listino è un prezzo, e i prezzi
                // si toccano da qui.
                NavigationLink {
                    ListiniView(client: client)
                } label: {
                    Label(String(localized: "Listini", bundle: .main),
                          systemImage: "eurosign.arrow.circlepath")
                }
            }
            ToolbarItem(id: "new", placement: .primaryAction) {
                // Senza categorie non c'è dove metterlo: prima si crea la categoria.
                NavigationLink {
                    MenuEditorView(client: client, item: nil, tuttiIPiatti: items,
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
        try? await MenuRepository(client: client).setSoldOut(itemId: item.id, !item.isSoldOut)
        await load()
    }

    private func load() async {
        loading = true; defer { loading = false }
        let repo = MenuRepository(client: client)
        async let loadedCategories = repo.categories()
        async let loadedItems = repo.items()
        categories = (try? await loadedCategories) ?? categories
        items = (try? await loadedItems) ?? items
    }
}

#if DEBUG
#Preview("Menù") {
    NavigationStack {
        MenuListView(client: AppModel.preview(.needsSetup).client,
                     categories: MenuCategory.previewList,
                     items: MenuItem.previewList)
    }
}
#endif
