import SwiftUI
import EMCore
import EMHardwareKit

/// Il menù in sola lettura: categorie e piatti col prezzo e lo stato esaurito.
///
/// Per battere un piatto o segnarlo esaurito si resta nella presa comande e nelle
/// scorciatoie Siri; qui è la vista d'insieme del listino della postazione.
struct MenuListView: View {
    let client: SupabaseClient
    @State private var categories: [MenuCategory] = []
    @State private var items: [MenuItem] = []
    @State private var loading = false

    init(client: SupabaseClient, categories: [MenuCategory] = [], items: [MenuItem] = []) {
        self.client = client
        _categories = State(initialValue: categories)
        _items = State(initialValue: items)
    }

    var body: some View {
        List {
            ForEach(categories) { category in
                Section(category.name) {
                    ForEach(items.filter { $0.categoryId == category.id }) { item in
                        HStack {
                            Text(item.name)
                            if item.soldOut {
                                Text("esaurito")
                                    .font(.caption2).foregroundStyle(.red)
                            }
                            Spacer()
                            Text("€ \(Money(cents: item.priceCents).formatted())")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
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
        .toolbar { RefreshButton(isLoading: loading) { Task { await load() } } }
        .task { await load() }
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
