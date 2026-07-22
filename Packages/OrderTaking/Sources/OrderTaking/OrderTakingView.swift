import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

public struct OrderTakingView: View {
    let tableName: String
    let categories: [MenuCategory]
    let items: [MenuItem]
    let draft: OrderDraft
    let isSending: Bool
    let onSend: () -> Void

    @State private var selectedCategoryID: UUID?
    @State private var configuringItem: MenuItem?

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
        HStack(spacing: 0) {
            categoryColumn
            Divider()
            dishGrid
            Divider()
            summaryColumn.frame(width: 320)
        }
        .navigationTitle("Tavolo \(tableName)")
        .onAppear { selectedCategoryID = selectedCategoryID ?? categories.first?.id }
        .sheet(item: $configuringItem) { item in
            DishConfigurationView(item: item) { quantity, variants, note, course in
                draft.add(item, quantity: quantity, variants: variants,
                          note: note, course: course)
            }
        }
    }

    private var categoryColumn: some View {
        List(categories, selection: $selectedCategoryID) { category in
            Text(category.name).font(.title3).tag(category.id)
        }
        .frame(width: 200)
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
}

private struct DishConfigurationView: View {
    let item: MenuItem
    let onAdd: (Int, [MenuItem.Variant], String?, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var selectedVariantNames: Set<String> = []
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
                        ForEach(item.variants, id: \.name) { variant in
                            Toggle(isOn: Binding(
                                get: { selectedVariantNames.contains(variant.name) },
                                set: { selected in
                                    if selected {
                                        selectedVariantNames.insert(variant.name)
                                    } else {
                                        selectedVariantNames.remove(variant.name)
                                    }
                                }
                            )) {
                                HStack {
                                    Text(variant.name)
                                    Spacer()
                                    if variant.priceDeltaCents != 0 {
                                        Text("+\(Money(cents: variant.priceDeltaCents).formatted())")
                                            .foregroundStyle(.secondary)
                                    }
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
                            selectedVariantNames.contains($0.name)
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
