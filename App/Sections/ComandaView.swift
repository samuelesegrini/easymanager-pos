import SwiftUI
import EMCoreDomain
import EMDesignSystem
import EMOrderTaking

/// La comanda di un tavolo: le righe già inviate, la chiamata delle portate, lo storno di un piatto, lo
/// spostamento del conto.
struct ComandaView: View {
    @State private var model: ComandaModel
    @State private var preconti: PrecontoModel
    @State private var daStornare: ComandaModel.Voce?
    @State private var scegliTavolo = false
    @State private var daUnire: TableStatus?
    /// Chiamata quando il conto è cambiato di tavolo: questa schermata non ha
    /// più un soggetto, e la conferma la mostra la lista.
    private let onMoved: (String?) -> Void

    init(model: ComandaModel, preconto: PrecontoModel, onMoved: @escaping (String?) -> Void) {
        _model = State(initialValue: model)
        _preconti = State(initialValue: preconto)
        self.onMoved = onMoved
    }

    var body: some View {
        List {
            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.avviso, avviso)) }
            }
            if let conferma = model.conferma {
                Section { EMNotice(EMNoticeState(.conferma, conferma)) }
            }
            if let prossima = model.prossimaPortata {
                Section {
                    Button {
                        Task { await model.chiama(portata: prossima) }
                    } label: {
                        Label("Via: \(ComandaModel.nome(portata: prossima))",
                              systemImage: "bell.and.waves.left.and.right")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .emTapTarget(.riga, allargaInLarghezza: true)
                    .disabled(model.inCorso)
                } footer: {
                    Text("La cucina vede già i piatti, ma aspetta la chiamata per cominciare.")
                }
            }
            ForEach(model.portate) { portata in
                Section {
                    ForEach(portata.voci) { voce in riga(voce) }
                } header: {
                    Text(ComandaModel.nome(portata: portata.numero))
                }
            }
            if !model.voci.isEmpty {
                Section {
                    LabeledContent("Totale righe") {
                        EMMoneyText(cents: model.totaleRigheCents, stile: .totale)
                    }
                } footer: {
                    if !model.puoStornare {
                        Text("Per stornare serve il permesso di annullare un conto.")
                    }
                }
            }
        }
        .overlay {
            if model.caricata, model.voci.isEmpty {
                ContentUnavailableView("Nessuna riga inviata", systemImage: "fork.knife")
            }
        }
        .navigationTitle("Tavolo \(model.tavolo.name)")
        .esitoPreconto(preconti)
        .toolbar {
            if let orderID = model.tavolo.orderId, !model.voci.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    PrecontoButton(model: preconti, orderID: orderID, tavolo: model.tavolo.name)
                }
            }
            // Il banco ha i suoi slot, con coperto e canale propri: non si sposta.
            if !model.tavolo.isCounter {
                ToolbarItem(placement: .primaryAction) {
                    Button("Sposta o unisci", systemImage: "arrow.left.arrow.right") {
                        scegliTavolo = true
                    }
                    .disabled(model.inCorso || model.destinazioni.isEmpty)
                }
            }
        }
        .task { await model.carica() }
        .refreshable { await model.carica() }
        .sheet(item: $daStornare) { voce in
            NavigationStack { StornoView(voce: voce, model: model) }
        }
        .sheet(isPresented: $scegliTavolo) {
            NavigationStack { sceltaTavolo }
        }
        .confirmationDialog(
            "Unire i due conti?",
            isPresented: Binding(get: { daUnire != nil }, set: { if !$0 { daUnire = nil } }),
            titleVisibility: .visible,
            presenting: daUnire
        ) { tavolo in
            Button("Unisci al tavolo \(tavolo.name)") { sposta(su: tavolo) }
        } message: { tavolo in
            Text("I due conti diventano uno solo, sul tavolo \(tavolo.name). Non si possono più dividere.")
        }
    }

    private func riga(_ voce: ComandaModel.Voce) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(voce.riga.quantity)x \(voce.riga.itemName)").font(.headline)
                ForEach(voce.scelte) { scelta in
                    Text("\(scelta.quantity)x \(scelta.itemName)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !voce.riga.variants.isEmpty {
                    Text(voce.riga.variants.map(\.name).joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = voce.riga.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Text(voce.riga.held == true ? String(localized: "Aspetta la chiamata") : voce.riga.status.nome)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            EMMoneyText(cents: voce.riga.unitPriceCents * voce.riga.quantity)
            Button("Storna", systemImage: "minus.circle") { daStornare = voce }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(!model.puoStornare || model.inCorso)
                .accessibilityLabel("Storna \(voce.riga.itemName)")
        }
        .emTapTarget(.riga, allargaInLarghezza: true)
    }

    private var sceltaTavolo: some View {
        List(model.destinazioni) { tavolo in
            Button {
                scegliTavolo = false
                if tavolo.occupied { daUnire = tavolo } else { sposta(su: tavolo) }
            } label: {
                LabeledContent(tavolo.name) {
                    Text(tavolo.occupied ? "Occupato: unisce i conti" : "Libero")
                }
            }
        }
        .navigationTitle("Dove va il tavolo \(model.tavolo.name)?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annulla") { scegliTavolo = false }
            }
        }
    }

    private func sposta(su tavolo: TableStatus) {
        Task {
            if await model.sposta(su: tavolo) { onMoved(model.avviso ?? model.conferma) }
        }
    }
}

/// Quanti pezzi togliere, e perché. Il motivo resta nel registro.
private struct StornoView: View {
    let voce: ComandaModel.Voce
    let model: ComandaModel
    @State private var quantita = 1
    @State private var motivo = ""
    @Environment(\.dismiss) private var dismiss

    private static let motivi = [
        String(localized: "Errore di battitura"),
        String(localized: "Il cliente ha cambiato idea"),
        String(localized: "Piatto non riuscito")
    ]

    var body: some View {
        Form {
            Section {
                if voce.riga.quantity > 1 {
                    Stepper("Da stornare: \(quantita) di \(voce.riga.quantity)",
                            value: $quantita, in: 1...voce.riga.quantity)
                }
                LabeledContent("Si toglie dal conto") {
                    EMMoneyText(cents: voce.riga.unitPriceCents * quantita)
                }
            } footer: {
                if voce.riga.status != .inviata {
                    Text("Il piatto è già in lavorazione: gli ingredienti restano scaricati dal magazzino.")
                }
            }
            Section("Motivo") {
                ForEach(Self.motivi, id: \.self) { pronto in
                    Button(pronto) { motivo = pronto }
                }
                TextField("Altro motivo", text: $motivo)
            }
            Section {
                Button("Storna", role: .destructive) {
                    Task {
                        await model.storna(voce, quantita: quantita, motivo: motivo)
                        dismiss()
                    }
                }
                .disabled(model.inCorso
                          || motivo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle(voce.riga.itemName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Annulla") { dismiss() }
            }
        }
    }
}

private extension EMCoreDomain.OrderLineStatus {
    var nome: String {
        switch self {
        case .inviata: String(localized: "Inviata")
        case .inPreparazione: String(localized: "In preparazione")
        case .pronta: String(localized: "Pronta")
        case .servita: String(localized: "Servita")
        }
    }
}
