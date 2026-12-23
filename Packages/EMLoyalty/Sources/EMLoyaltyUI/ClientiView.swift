public import EMLoyalty
public import SwiftUI
import EMDesignSystem
public import EMHardwareKit
import EMMoney
#if DEBUG
// Le preview usano le fixture pubbliche del prodotto di test.
internal import EMLoyaltyTesting
#endif

/// L'anagrafica clienti con il saldo punti: si cerca, si scansiona una tessera,
/// si crea un cliente nuovo. Alla cassa il riscatto avviene sul conto (Checkout);
/// qui si gestiscono le persone.
public struct ClientiView: View {
    private let data: any LoyaltyData
    @State private var model: LoyaltyModel
    @State private var search = ""
    @State private var manualCode = ""
    @State private var showManual = false
    @State private var creating = false
    @State private var selected: CustomerPoints?
    private let managesPersonalData: Bool
    private let showsProfiles: Bool

    /// Crea l'anagrafica clienti.
    /// - Parameters:
    ///   - data: Da dove arrivano clienti, punti e sospesi.
    ///   - scanner: Il lettore di tessere, se la postazione ne ha uno.
    ///   - managesPersonalData: Apre la scheda del cliente, da cui i suoi dati si
    ///     esportano e si cancellano. Da accendere solo per chi può farlo; il
    ///     permesso lo controlla comunque il server.
    ///   - showsProfiles: Apre la scheda con visite, nota, etichette e allergie.
    ///     Da accendere solo se `data` implementa ``LoyaltyData/profile(customerID:)``.
    public init(
        data: any LoyaltyData,
        scanner: (any ScanDevice)? = nil,
        managesPersonalData: Bool = false,
        showsProfiles: Bool = false
    ) {
        self.data = data
        self.managesPersonalData = managesPersonalData
        self.showsProfiles = showsProfiles
        _model = State(initialValue: LoyaltyModel(data: data, scanner: scanner))
    }

    private var shown: [CustomerPoints] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return model.customers }
        return model.customers.filter {
            $0.name.lowercased().contains(q) || ($0.cardCode?.lowercased().contains(q) ?? false)
        }
    }

    public var body: some View {
        List {
            if let cliente = model.scanned {
                Section("Tessera letta") {
                    CustomerRow(customer: cliente)
                    Button("Chiudi", systemImage: "xmark") { model.clearScanned() }
                }
            }
            if model.cardNotFound {
                Section {
                    EMNotice(EMNoticeState(.avviso,
                        String(localized: "Tessera non riconosciuta", bundle: .module)))
                    Button("Crea cliente con questa tessera") { creating = true }
                }
            }
            // I sospesi stanno in cima: sono soldi che il locale deve ancora
            // prendere, e finché non li prende è la prima cosa da vedere qui.
            if !model.openBalances.isEmpty {
                Section("Da saldare") {
                    ForEach(model.openBalances) { saldo in
                        NavigationLink(value: saldo.id) {
                            SaldoRow(saldo: saldo)
                        }
                    }
                }
            }
            Section("Clienti") {
                ForEach(shown) { customer in
                    if managesPersonalData || showsProfiles {
                        // Senza la forma, in mezzo alla riga il tocco cade nel vuoto.
                        Button { selected = customer } label: {
                            CustomerRow(customer: customer).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Apre la scheda del cliente", bundle: .module))
                    } else {
                        CustomerRow(customer: customer)
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Nome o tessera")
        .overlay {
            if model.customers.isEmpty && !model.isLoading {
                ContentUnavailableView("Nessun cliente", systemImage: "person.crop.circle",
                                       description: Text("Crea il primo cliente per iniziare a dare punti."))
            }
        }
        .navigationTitle("Clienti")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink {
                    RegolePuntiView(data: data)
                } label: {
                    Label("Regole punti", systemImage: "slider.horizontal.3")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Nuovo", systemImage: "person.badge.plus") { creating = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Button("Tessera", systemImage: "qrcode.viewfinder") {
                    if model.canScan { Task { await model.scanCard() } } else { showManual = true }
                }
            }
        }
        .alert("Codice tessera", isPresented: $showManual) {
            TextField("Codice", text: $manualCode)
            Button("Cerca") {
                let code = manualCode; manualCode = ""
                Task { await model.lookup(card: code) }
            }
            Button("Annulla", role: .cancel) { manualCode = "" }
        } message: {
            Text("Senza fotocamera si digita il codice stampato sulla tessera.")
        }
        .sheet(isPresented: $creating) {
            NuovoClienteSheet(model: model)
        }
        .sheet(item: $selected) {
            SchedaClienteSheet(model: model, customer: $0,
                               managesPersonalData: managesPersonalData, showsProfile: showsProfiles)
        }
        .task { await model.load() }
    }
}

/// Una riga di debito: chi deve, da quando, e quanto.
struct SaldoRow: View {
    let saldo: CustomerOpenBalance

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(saldo.name).font(.headline)
                if let da = saldo.oldestAt {
                    Text("dal \(da.formatted(date: .abbreviated, time: .omitted)) · \(saldo.ordersCount) cont\(saldo.ordersCount == 1 ? "o" : "i")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            EMMoneyText(cents: saldo.balanceCents, stile: .totale)
        }
    }
}

/// Una riga cliente: nome, contatto, tessera e saldo punti.
struct CustomerRow: View {
    let customer: CustomerPoints

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(customer.name).font(.headline)
                if let card = customer.cardCode {
                    Text(card).font(.caption).monospaced().foregroundStyle(.secondary)
                } else {
                    Text("senza tessera").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text("\(customer.punti) punti")
                .monospacedDigit()
                .foregroundStyle(customer.punti > 0 ? .primary : .secondary)
        }
    }
}

/// Il foglio di creazione cliente.
struct NuovoClienteSheet: View {
    let model: LoyaltyModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var contact = ""
    @State private var card = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome", text: $name)
                TextField("Contatto (telefono o email)", text: $contact)
                // ponytail: niente .textInputAutocapitalization, è solo iOS e il
                // package compila anche per macOS (i test girano sull'host).
                TextField("Codice tessera", text: $card)
                if let err = model.lastError {
                    EMNotice(EMNoticeState(.errore, err))
                }
            }
            .navigationTitle("Nuovo cliente")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            await model.create(name: name.trimmingCharacters(in: .whitespaces),
                                               contact: contact.isEmpty ? nil : contact,
                                               cardCode: card.isEmpty ? nil : card)
                            dismiss()
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

#if DEBUG
#Preview("Riga cliente") {
    List { ForEach(CustomerPoints.previewList) { CustomerRow(customer: $0) } }
}
#endif
