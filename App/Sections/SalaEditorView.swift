import SwiftUI
import EMCore
import EMDesignSystem

/// Le sale e i tavoli del locale: crearli, rinominarli, cambiare i posti.
///
/// È la metà che mancava del Piano 3, che prometteva un «editor mappa» e aveva
/// consegnato solo la parte che legge. Fino a qui la mappa arrivava dalle 86
/// righe di `seed.sql`: il locale non poteva aggiungere il dehors a maggio,
/// spostare un tavolo, o cambiare i posti di una sala.
struct SalaEditorView: View {
    let client: SupabaseClient

    @State private var sale: [Room] = []
    @State private var tavoli: [TableStatus] = []
    @State private var avviso: EMNoticeState?
    @State private var caricamento = false
    @State private var salaInModifica: Room?
    @State private var nuovaSala = false

    private var repo: TableRepository { TableRepository(client: client) }

    var body: some View {
        List {
            ForEach(sale) { sala in
                Section {
                    ForEach(tavoli.filter { $0.roomId == sala.id }) { tavolo in
                        NavigationLink {
                            TavoloEditorView(client: client, sala: sala, tavolo: tavolo)
                        } label: {
                            LabeledContent(tavolo.name) {
                                Text("\(tavolo.seats) posti")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .emTapTarget(.riga, allargaInLarghezza: true)
                    }
                    NavigationLink {
                        TavoloEditorView(client: client, sala: sala, tavolo: nil)
                    } label: {
                        Label("Aggiungi tavolo", systemImage: "plus")
                    }
                    .emTapTarget(.riga, allargaInLarghezza: true)
                } header: {
                    HStack {
                        Text(sala.name)
                        Spacer()
                        Button("Rinomina") { salaInModifica = sala }
                            .font(.caption)
                    }
                }
            }
        }
        .overlay {
            if sale.isEmpty && !caricamento {
                ContentUnavailableView(
                    "Nessuna sala", systemImage: "square.grid.2x2",
                    description: Text("Una sala e i suoi tavoli sono la prima cosa che serve: senza, non si apre un conto."))
            }
        }
        .emNotice($avviso)
        .navigationTitle("Sale e tavoli")
        .toolbar {
            RefreshButton(isLoading: caricamento) { Task { await carica() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Nuova sala", systemImage: "plus") { nuovaSala = true }
            }
        }
        .sheet(isPresented: $nuovaSala) {
            NavigationStack { SalaSchedaView(client: client, sala: nil) }
        }
        .sheet(item: $salaInModifica) { sala in
            NavigationStack { SalaSchedaView(client: client, sala: sala) }
        }
        .onChange(of: nuovaSala) { _, aperto in if !aperto { Task { await carica() } } }
        .onChange(of: salaInModifica == nil) { _, chiuso in
            if chiuso { Task { await carica() } }
        }
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        do {
            sale = try await repo.rooms()
            tavoli = try await repo.tableStatus()
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}

/// La scheda di una sala: nome, ordine, e il coperto che le appartiene.
private struct SalaSchedaView: View {
    let client: SupabaseClient
    let sala: Room?

    @State private var nome: String
    @State private var ordine: Int
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @Environment(\.dismiss) private var dismiss

    init(client: SupabaseClient, sala: Room?) {
        self.client = client
        self.sala = sala
        _nome = State(initialValue: sala?.name ?? "")
        _ordine = State(initialValue: sala?.sort ?? 0)
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                Stepper("Ordine \(ordine)", value: $ordine, in: 0...99)
            } footer: {
                Text("L'ordine decide come le sale si susseguono nel selettore, in sala e in cassa.")
            }
            if sala != nil {
                Section {
                    Button(role: .destructive) { Task { await elimina() } } label: {
                        Label("Elimina sala", systemImage: "trash")
                    }
                    .disabled(inCorso)
                } footer: {
                    Text("Se ne vanno anche i suoi tavoli. Non si può se un tavolo ha dei conti nello storico: quelli devono continuare a dire su che tavolo sono stati.")
                }
            }
            if let avviso { Section { EMNotice(avviso) } }
            Section {
                EMButton(inCorso ? "Attendere…" : "Salva") { Task { await salva() } }
                    .disabled(inCorso || nome.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(sala == nil ? "Nuova sala" : "Sala")
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            try await TableRepository(client: client).saveRoom(
                id: sala?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces), sort: ordine)
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }

    private func elimina() async {
        guard let sala else { return }
        inCorso = true; defer { inCorso = false }
        do {
            try await TableRepository(client: client).deleteRoom(id: sala.id)
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, String(
                localized: "Questa sala non si può eliminare: un suo tavolo ha dei conti nello storico."))
        }
    }
}

/// La scheda di un tavolo: nome, posti, forma e dove sta sulla mappa.
private struct TavoloEditorView: View {
    let client: SupabaseClient
    let sala: Room
    let tavolo: TableStatus?

    @State private var nome: String
    @State private var posti: Int
    @State private var forma: String
    @State private var x: Double
    @State private var y: Double
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @Environment(\.dismiss) private var dismiss

    /// Le forme che lo schema accetta (`tables.shape`, migrazione `00003`).
    private static let forme = ["square", "round", "rect"]

    init(client: SupabaseClient, sala: Room, tavolo: TableStatus?) {
        self.client = client
        self.sala = sala
        self.tavolo = tavolo
        _nome = State(initialValue: tavolo?.name ?? "")
        _posti = State(initialValue: tavolo?.seats ?? 4)
        _forma = State(initialValue: tavolo?.shape ?? "square")
        _x = State(initialValue: tavolo?.posX ?? 100)
        _y = State(initialValue: tavolo?.posY ?? 100)
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                Stepper("\(posti) posti", value: $posti, in: 1...30)
                Picker("Forma", selection: $forma) {
                    ForEach(Self.forme, id: \.self) { Text(etichetta($0)).tag($0) }
                }
            } header: {
                Text("Tavolo")
            } footer: {
                Text("Il nome è quello che la sala grida: «il quattro». Dentro una sala non se ne possono ripetere due.")
            }

            Section {
                Stepper("Sinistra \(Int(x))", value: $x, in: 0...2000, step: 10)
                Stepper("Alto \(Int(y))", value: $y, in: 0...2000, step: 10)
            } header: {
                Text("Posizione sulla mappa")
            } footer: {
                Text("Dove il tavolo si disegna. Non deve somigliare alla pianta vera al centimetro: basta che chi guarda riconosca la sala.")
            }

            if tavolo != nil {
                Section {
                    Button(role: .destructive) { Task { await elimina() } } label: {
                        Label("Elimina tavolo", systemImage: "trash")
                    }
                    .disabled(inCorso)
                } footer: {
                    Text("Non si può se ha dei conti nello storico. In quel caso conviene rinominarlo o spostarlo fuori dalla mappa.")
                }
            }

            if let avviso { Section { EMNotice(avviso) } }

            Section {
                EMButton(inCorso ? "Attendere…" : "Salva") { Task { await salva() } }
                    .disabled(inCorso || nome.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(tavolo == nil ? "Nuovo tavolo" : (tavolo?.name ?? ""))
    }

    private func etichetta(_ forma: String) -> String {
        switch forma {
        case "square": String(localized: "Quadrato")
        case "round": String(localized: "Rotondo")
        case "rect": String(localized: "Rettangolare")
        default: forma
        }
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            try await TableRepository(client: client).saveTable(
                id: tavolo?.tableId ?? UUID(), roomId: sala.id,
                name: nome.trimmingCharacters(in: .whitespaces),
                seats: posti, posX: x, posY: y, shape: forma)
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, String(
                localized: "Non salvato: in questa sala c'è già un tavolo con questo nome."))
        }
    }

    private func elimina() async {
        guard let tavolo else { return }
        inCorso = true; defer { inCorso = false }
        do {
            try await TableRepository(client: client).deleteTable(id: tavolo.tableId)
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, String(
                localized: "Questo tavolo non si può eliminare: ha dei conti nello storico."))
        }
    }
}
