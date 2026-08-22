import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La ricerca del menù a parole: «primi senza glutine sotto 12 euro».
///
/// Interpreta la richiesta col modello on-device (``MenuSearch``) e mostra i
/// piatti che combaciano. La ricerca parte all'invio, non a ogni tasto: far
/// girare il modello a ogni lettera costerebbe senza servire a nulla.
///
/// Se Apple Intelligence non è disponibile su questo device, ``MenuSearch``
/// ripiega su una ricerca testuale e la vista lo dice, invece di far finta.
struct MenuSearchView: View {
    /// L'esempio di cosa si può digitare.
    ///
    /// Il simbolo dell'euro qui è **prosa**, non un importo da rendere: è parte
    /// della frase che l'utente potrebbe scrivere. `EMMoneyText` formatta un
    /// numero, e qui non c'è un numero da formattare.
    private static let esempioRicerca = String(localized: "Primi senza glutine sotto 12 €")  // prosa, non un importo

    let client: SupabaseClient

    @State private var query = ""
    @State private var categories: [MenuCategory] = []
    @State private var items: [MenuItem] = []
    @State private var results: [MenuItem] = []
    @State private var searching = false
    @State private var didSearch = false

    init(client: SupabaseClient, categories: [MenuCategory] = [], items: [MenuItem] = []) {
        self.client = client
        _categories = State(initialValue: categories)
        _items = State(initialValue: items)
    }

    var body: some View {
        List(results) { item in
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(item.name)
                    Spacer()
                    EMMoneyText(cents: item.priceCents)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if !item.allergens.isEmpty {
                    Text(item.allergens.map(\.label).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay { status }
        .navigationTitle("Cerca")
        .searchable(text: $query, prompt: Self.esempioRicerca)
        .onSubmit(of: .search) { Task { await search() } }
        .task { await loadMenu() }
    }

    /// Cosa mostrare quando la lista è vuota: in attesa, in corso, o senza esiti.
    @ViewBuilder
    private var status: some View {
        if searching {
            ProgressView()
        } else if results.isEmpty && didSearch {
            ContentUnavailableView.search(text: query)
        } else if results.isEmpty {
            ContentUnavailableView {
                Label("Cerca nel menù", systemImage: "magnifyingglass")
            } description: {
                Text(MenuSearch.isAvailable
                     ? "Descrivi cosa cerchi: categoria, prezzo massimo, allergeni da evitare."
                     : "Su questo dispositivo la ricerca è per nome: l'intelligenza on-device non è disponibile.")
            }
        }
    }

    private func loadMenu() async {
        let repo = MenuRepository(client: client)
        async let loadedCategories = repo.categories()
        async let loadedItems = repo.items()
        categories = (try? await loadedCategories) ?? categories
        items = (try? await loadedItems) ?? items
    }

    private func search() async {
        searching = true
        defer { searching = false; didSearch = true }
        results = await MenuSearch.search(query, in: items, categories: categories)
    }
}

#if DEBUG
// Il modello on-device non gira in preview: qui si vede lo stato iniziale, che è
// quello che il cameriere trova aprendo la sezione.
#Preview("Cerca — iniziale") {
    NavigationStack {
        MenuSearchView(client: AppModel.preview(.needsSetup).client,
                       categories: MenuCategory.previewList,
                       items: MenuItem.previewList)
    }
}
#endif
