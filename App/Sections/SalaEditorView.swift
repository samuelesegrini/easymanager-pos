import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// Le sale e i tavoli del locale: crearli, rinominarli, cambiare i posti, e
/// sistemarli sulla pianta trascinandoli (``MappaSalaView``).
///
/// È la metà che mancava del Piano 3, che prometteva un «editor mappa» e aveva
/// consegnato solo la parte che legge. Fino a qui la mappa arrivava dalle 86
/// righe di `seed.sql`: il locale non poteva aggiungere il dehors a maggio,
/// spostare un tavolo, o cambiare i posti di una sala.
struct SalaEditorView: View {
    let tables: any FloorAdminData

    @State private var model: SalaEditorModel
    @State private var salaInModifica: Room?
    @State private var nuovaSala = false

    init(tables: any FloorAdminData) {
        self.tables = tables
        _model = State(wrappedValue: SalaEditorModel(tables: tables))
    }


    var body: some View {
        List {
            ForEach(model.sale) { sala in
                Section {
                    ForEach(model.tavoli(di: sala)) { tavolo in
                        NavigationLink {
                            TavoloEditorView(tables: tables, sala: sala, tavolo: tavolo)
                        } label: {
                            LabeledContent(tavolo.name) {
                                Text("\(tavolo.seats) posti")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .emTapTarget(.riga, allargaInLarghezza: true)
                    }
                    NavigationLink {
                        TavoloEditorView(tables: tables, sala: sala, tavolo: nil)
                    } label: {
                        Label("Aggiungi tavolo", systemImage: "plus")
                    }
                    .emTapTarget(.riga, allargaInLarghezza: true)
                } header: {
                    HStack {
                        Text(sala.name)
                        Spacer()
                        NavigationLink {
                            MappaSalaView(tables: tables, sala: sala, tavoli: model.tavoli(di: sala))
                                .onDisappear { Task { await model.carica() } }
                        } label: {
                            Label("Pianta", systemImage: "square.grid.3x3.topleft.filled")
                        }
                        .font(.caption)
                        .disabled(model.tavoli(di: sala).isEmpty)
                        Button("Rinomina") { salaInModifica = sala }
                            .font(.caption)
                    }
                }
            }
        }
        .overlay {
            if model.sale.isEmpty && !model.caricamento {
                ContentUnavailableView(
                    "Nessuna sala", systemImage: "square.grid.2x2",
                    description: Text("Una sala e i suoi tavoli sono la prima cosa che serve: senza, non si apre un conto."))
            }
        }
        .emNotice($model.avviso)
        .navigationTitle("Sale e tavoli")
        .toolbar {
            RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Nuova sala", systemImage: "plus") { nuovaSala = true }
            }
        }
        .sheet(isPresented: $nuovaSala) {
            NavigationStack { SalaSchedaView(tables: tables, sala: nil) }
        }
        .sheet(item: $salaInModifica) { sala in
            NavigationStack { SalaSchedaView(tables: tables, sala: sala) }
        }
        .onChange(of: nuovaSala) { _, aperto in if !aperto { Task { await model.carica() } } }
        .onChange(of: salaInModifica == nil) { _, chiuso in
            if chiuso { Task { await model.carica() } }
        }
        .task { await model.carica() }
    }
}

/// La scheda di una sala: nome, ordine, e il coperto che le appartiene.
private struct SalaSchedaView: View {
    @State private var model: SalaSchedaModel
    @Environment(\.dismiss) private var dismiss

    init(tables: any FloorAdminData, sala: Room?) {
        _model = State(wrappedValue: SalaSchedaModel(tables: tables, sala: sala))
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $model.nome)
                Stepper("Ordine \(model.ordine)", value: $model.ordine, in: 0...99)
            } footer: {
                Text("L'ordine decide come le sale si susseguono nel selettore, in sala e in cassa.")
            }
            if model.esistente {
                Section {
                    Button(role: .destructive) { Task { await model.elimina() } } label: {
                        Label("Elimina sala", systemImage: "trash")
                    }
                    .disabled(model.inCorso)
                } footer: {
                    Text("Se ne vanno anche i suoi tavoli. Non si può se un tavolo ha dei conti nello storico: quelli devono continuare a dire su che tavolo sono stati.")
                }
            }
            if let avviso = model.avviso { Section { EMNotice(avviso) } }
            Section {
                EMButton(model.inCorso ? "Attendere…" : "Salva") { Task { await model.salva() } }
                    .disabled(!model.puoSalvare)
            }
        }
        .navigationTitle(model.esistente ? "Sala" : "Nuova sala")
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
    }
}

/// La scheda di un tavolo: nome, posti, forma e dove sta sulla mappa.
private struct TavoloEditorView: View {
    @State private var model: TavoloEditorModel
    @Environment(\.dismiss) private var dismiss

    init(tables: any FloorAdminData, sala: Room, tavolo: TableStatus?) {
        _model = State(wrappedValue: TavoloEditorModel(
            tables: tables, sala: sala, tavolo: tavolo
        ))
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $model.nome)
                Stepper("\(model.posti) posti", value: $model.posti, in: 1...30)
                Picker("Forma", selection: $model.forma) {
                    ForEach(TavoloEditorModel.forme, id: \.self) { Text(etichetta($0)).tag($0) }
                }
            } header: {
                Text("Tavolo")
            } footer: {
                Text("Il nome è quello che la sala grida: «il quattro». Dentro una sala non se ne possono ripetere due.")
            }

            Section {
                Stepper("Sinistra \(Int(model.x))", value: $model.x, in: 0...2000, step: 10)
                Stepper("Alto \(Int(model.y))", value: $model.y, in: 0...2000, step: 10)
            } header: {
                Text("Posizione sulla mappa")
            } footer: {
                Text("Dove il tavolo si disegna. Si fa prima dalla Pianta della sala, trascinandolo; qui c'è il valore preciso.")
            }

            if model.esistente {
                Section {
                    Button(role: .destructive) { Task { await model.elimina() } } label: {
                        Label("Elimina tavolo", systemImage: "trash")
                    }
                    .disabled(model.inCorso)
                } footer: {
                    Text("Non si può se ha dei conti nello storico. In quel caso conviene rinominarlo o spostarlo fuori dalla mappa.")
                }
            }

            if let avviso = model.avviso { Section { EMNotice(avviso) } }

            Section {
                EMButton(model.inCorso ? "Attendere…" : "Salva") { Task { await model.salva() } }
                    .disabled(!model.puoSalvare)
            }
        }
        .navigationTitle(model.esistente ? model.nome : String(localized: "Nuovo tavolo"))
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
    }

    private func etichetta(_ forma: String) -> String {
        switch forma {
        case "square": String(localized: "Quadrato")
        case "round": String(localized: "Rotondo")
        case "rect": String(localized: "Rettangolare")
        default: forma
        }
    }
}
