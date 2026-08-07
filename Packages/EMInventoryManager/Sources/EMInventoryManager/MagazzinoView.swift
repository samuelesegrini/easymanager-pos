import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit

/// Il magazzino: giacenze in lista, e in cima il gesto che conta — scansiona.
/// Un codice noto apre il carico già puntato sul prodotto; un codice sconosciuto
/// propone di crearlo. Senza scanner (simulatore, o lettore assente) il codice si
/// digita: il flusso resta lo stesso.
public struct MagazzinoView: View {
    @State private var model: InventoryModel
    @State private var showCarico = false
    @State private var showNuovo = false
    @State private var manualCode = ""
    @State private var showManual = false
    private let scanner: (any BarcodeSource)?

    public init(client: SupabaseClient, staffId: UUID?, scanner: (any BarcodeSource)? = nil) {
        _model = State(initialValue: InventoryModel(client: client, staffId: staffId))
        self.scanner = scanner
    }

    enum Tab: String, CaseIterable, Identifiable {
        case giacenze, scadenze, spesa
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .giacenze: "Giacenze"
            case .scadenze: "Scadenze"
            case .spesa: "Lista spesa"
            }
        }
    }
    @State private var tab: Tab = .giacenze

    public var body: some View {
        VStack(spacing: 0) {
            Picker("Vista", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            switch tab {
            case .giacenze: giacenze
            case .scadenze: ScadenzeView(model: model)
            case .spesa: ListaSpesaView(model: model)
            }
        }
        .navigationTitle("Magazzino")
        // Piazzamenti portabili: il pacchetto compila anche per macOS (i test girano
        // sull'host), dove `topBarLeading`/`topBarTrailing` non esistono.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Scansiona", systemImage: "barcode.viewfinder") {
                    if scanner != nil { Task { await scanOne() } } else { showManual = true }
                }
            }
            ToolbarItem(placement: .navigation) {
                Button("Aggiorna", systemImage: "arrow.clockwise") { Task { await model.load() } }
                    .disabled(model.isLoading)
            }
        }
        .task { await model.load() }
        // Codice a mano: stessa strada dello scanner, solo l'ingresso cambia.
        .alert("Codice a barre", isPresented: $showManual) {
            TextField("Codice", text: $manualCode)
            Button("Cerca") { Task { await handle(code: manualCode); manualCode = "" } }
            Button("Annulla", role: .cancel) { manualCode = "" }
        }
        .sheet(isPresented: $showCarico) {
            if let product = model.scanned {
                CaricoSheet(product: product) { qty, expiry, lot in
                    Task { await model.carico(productId: product.id, quantity: qty,
                                              expiry: expiry, lot: lot) }
                }
            }
        }
        .sheet(isPresented: $showNuovo) {
            NuovoProdottoSheet(barcode: model.lastScannedCode) { name, unit, minStock in
                Task {
                    await model.createAndLoad(barcode: model.lastScannedCode, name: name,
                                              unit: unit, minStock: minStock)
                    showCarico = model.scanned != nil
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let err = model.lastError {
                EMNotice(EMNoticeState(.errore, err)).padding(8)
            }
        }
    }

    private var giacenze: some View {
        List(model.stock) { item in
            Button {
                Task { await model.lookup(barcode: item.barcode ?? ""); showCarico = true }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.headline)
                        if item.giacenza < item.minStock {
                            Text("sotto soglia (min \(quantita(item.minStock)) \(item.unit))")
                                .font(.caption)
                                .foregroundStyle(EMPalette.accento(.attesa))
                        }
                    }
                    Spacer()
                    Text("\(quantita(item.giacenza)) \(item.unit)")
                        .monospacedDigit()
                        .foregroundStyle(item.giacenza < item.minStock
                                         ? AnyShapeStyle(EMPalette.accento(.attesa))
                                         : AnyShapeStyle(.primary))
                }
            }
            .buttonStyle(.plain)
            .emTapTarget(.riga, allargaInLarghezza: true)
        }
        .overlay {
            if model.stock.isEmpty {
                ContentUnavailableView("Magazzino vuoto", systemImage: "shippingbox",
                                       description: Text("Scansiona un prodotto per iniziare."))
            }
        }
    }

    /// Legge un solo codice dallo scanner e lo tratta. Un codice per gesto: la
    /// fotocamera continuerebbe a sparare lo stesso barcode finché è inquadrato.
    private func scanOne() async {
        guard let scanner else { return }
        for await code in scanner.codes {
            await handle(code: code)
            break
        }
    }

    private func handle(code: String) async {
        guard !code.isEmpty else { return }
        await model.lookup(barcode: code)
        if model.scanned != nil { showCarico = true } else { showNuovo = true }
    }
}

/// Il carico in due tap: quantità e (se serve) scadenza e lotto.
struct CaricoSheet: View {
    let product: ProductStock
    let onSave: (Double, Date?, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1.0
    @State private var hasExpiry = false
    @State private var expiry = Date()
    @State private var lot = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(product.name) {
                    Stepper("Quantità \(quantita(quantity)) \(product.unit)",
                            value: $quantity, in: 0.1...999, step: 1)
                    Text("Giacenza attuale \(quantita(product.giacenza)) \(product.unit)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle("Ha una scadenza", isOn: $hasExpiry)
                    if hasExpiry {
                        DatePicker("Scadenza", selection: $expiry, displayedComponents: .date)
                    }
                    TextField("Lotto (facoltativo)", text: $lot)
                }
            }
            .navigationTitle("Carico")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        onSave(quantity, hasExpiry ? expiry : nil,
                               lot.isEmpty ? nil : lot)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", role: .cancel) { dismiss() }
                }
            }
        }
    }
}

/// Barcode sconosciuto: si crea il prodotto senza uscire dal flusso di scansione.
struct NuovoProdottoSheet: View {
    let barcode: String?
    let onCreate: (String, String, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unit = "pz"
    @State private var minStock = 0.0

    var body: some View {
        NavigationStack {
            Form {
                if let barcode {
                    LabeledContent("Codice", value: barcode)
                }
                TextField("Nome", text: $name)
                Picker("Unità", selection: $unit) {
                    Text("pz").tag("pz"); Text("kg").tag("kg"); Text("l").tag("l")
                }
                Stepper("Soglia minima \(quantita(minStock))", value: $minStock, in: 0...999)
            }
            .navigationTitle("Nuovo prodotto")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crea") { onCreate(name, unit, minStock); dismiss() }
                        .disabled(name.isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", role: .cancel) { dismiss() }
                }
            }
        }
    }
}

#if DEBUG
#Preview("Carico") {
    CaricoSheet(product: ProductStock(productId: UUID(), name: "Farina", barcode: "800123",
                                      unit: "kg", minStock: 5, giacenza: 10)) { _, _, _ in }
}

#Preview("Nuovo prodotto") {
    NuovoProdottoSheet(barcode: "8001234567890") { _, _, _ in }
}
#endif
