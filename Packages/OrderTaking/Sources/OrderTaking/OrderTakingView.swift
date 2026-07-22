import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

enum OrderTakingViewState {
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

public struct OrderTakingView: View {
    let tableName: String
    let categories: [MenuCategory]
    let items: [MenuItem]
    let draft: OrderDraft
    let isSending: Bool
    let onSend: () -> Void

    @State private var selectedCategoryID: UUID?
    @State private var configuringItem: MenuItem?
    @State private var isShowingDraftSummary = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    public init(tableName: String, categories: [MenuCategory], items: [MenuItem],
                draft: OrderDraft, isSending: Bool,
                onSend: @escaping () -> Void) {
        self.tableName = tableName
        self.categories = categories
        self.items = items
        self.draft = draft
        self.isSending = isSending
        self.onSend = onSend
    }

    public var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                compactLayout
            } else {
                regularLayout
            }
        }
        .navigationTitle("Tavolo \(tableName)")
        .onAppear { reconcileCategorySelection(for: categories) }
        .onChange(of: categories) { _, categories in
            reconcileCategorySelection(for: categories)
        }
        .sheet(isPresented: $isShowingDraftSummary) {
            NavigationStack {
                summaryContent
                    .navigationTitle("Comanda")
            }
        }
        .sheet(item: $configuringItem) { item in
            DishConfigurationView(item: item) { quantity, variants, note, course in
                draft.add(item, quantity: quantity, variants: variants,
                          note: note, course: course)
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
                                Text("\(item.variants.count) varianti")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if !item.allergens.isEmpty {
                                Text(item.allergens.joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 90)
                        .background(Color.secondary.opacity(item.soldOut ? 0.05 : 0.12))
                        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(item.soldOut || isSending)
                    .opacity(item.soldOut ? 0.4 : 1)
                }
            }
            .padding()
        }
    }

    private var summaryColumn: some View {
        summaryContent
    }

    private var summaryContent: some View {
        VStack(spacing: 0) {
            List {
                ForEach(draft.items) { line in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Button { draft.changeQuantity(line.id, to: line.quantity - 1) } label: {
                                Image(systemName: "minus.circle")
                            }
                            Text("\(line.quantity) × \(line.name)")
                            Button { draft.changeQuantity(line.id, to: line.quantity + 1) } label: {
                                Image(systemName: "plus.circle")
                            }
                            .disabled(line.quantity >= 99)
                            Spacer()
                            Text(line.total.formatted())
                        }
                        ForEach(line.variants, id: \.self) { variant in
                            Text("  \(variant.name)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let note = line.note {
                            Text("  \(note)").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("portata \(line.course)")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                    .swipeActions {
                        Button("Togli", role: .destructive) { draft.remove(line.id) }
                    }
                }
            }

            HStack {
                Text("Totale").font(.headline)
                Spacer()
                Text(draft.total.formatted()).font(.headline)
            }
            .padding(.horizontal)

            if isSending {
                ProgressView("Invio comanda…").padding()
            } else {
                EMButton("Invia comanda", action: onSend)
                    .disabled(draft.isEmpty)
                    .padding()
            }
        }
    }

    private var compactDraftSummaryButton: some View {
        Button { isShowingDraftSummary = true } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text("Comanda")
                    Text("\(draft.items.count) righe")
                        .font(.caption)
                }
                Spacer()
                if isSending {
                    ProgressView()
                } else {
                    Text(draft.total.formatted()).font(.headline)
                }
                Image(systemName: "cart")
            }
            .padding()
        }
        .buttonStyle(.borderedProminent)
        .padding([.horizontal, .top])
        .accessibilityLabel("Apri comanda")
        .accessibilityValue("\(draft.items.count) righe, totale \(draft.total.formatted())")
    }

    private func reconcileCategorySelection(for categories: [MenuCategory]) {
        selectedCategoryID = OrderTakingViewState.reconciledCategorySelection(
            selectedCategoryID, categories: categories
        )
    }
}

private struct DishConfigurationView: View {
    let item: MenuItem
    let onAdd: (Int, [MenuItem.Variant], String?, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var selectedVariants: Set<MenuItem.Variant> = []
    @State private var note = ""
    @State private var course = 1

    var body: some View {
        NavigationStack {
            Form {
                Section("Quantità") {
                    Stepper("\(quantity)", value: $quantity, in: 1...99)
                }
                if !item.variants.isEmpty {
                    Section("Varianti") {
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
                Section("Portata") {
                    Picker("Portata", selection: $course) {
                        Text("1ª").tag(1)
                        Text("2ª").tag(2)
                        Text("Dessert").tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Nota") {
                    TextField("Es. ben cotta", text: $note, axis: .vertical)
                }
            }
            .navigationTitle(item.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aggiungi") {
                        let variants = item.variants.filter {
                            selectedVariants.contains($0)
                        }
                        onAdd(quantity, variants, note, course)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
