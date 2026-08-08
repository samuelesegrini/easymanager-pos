import SwiftUI
import EMCore
import EMDesignSystem

/// Le categorie del menù: Antipasti, Primi, Bevande.
///
/// Non esistevano affatto come schermata — né per crearle né per cancellarle —
/// e `saveCategory` era nel repository senza chiamanti. Il guaio non è di
/// completezza: `MenuListView` disabilita «Nuovo piatto» quando non ci sono
/// categorie, quindi **su un'installazione vuota non si poteva creare niente**.
/// La prima categoria arrivava da `seed.sql`.
struct CategorieView: View {
    let client: SupabaseClient

    @State private var categorie: [MenuCategory] = []
    @State private var piatti: [MenuItem] = []
    @State private var avviso: EMNoticeState?
    @State private var caricamento = false
    @State private var inModifica: MenuCategory?
    @State private var nuova = false

    private var repo: MenuRepository { MenuRepository(client: client) }

    var body: some View {
        List {
            ForEach(categorie) { categoria in
                Button { inModifica = categoria } label: {
                    LabeledContent(categoria.name) {
                        Text("\(quantiPiatti(categoria)) piatti")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .emTapTarget(.riga, allargaInLarghezza: true)
            }
        }
        .overlay {
            if categorie.isEmpty && !caricamento {
                ContentUnavailableView(
                    "Nessuna categoria", systemImage: "square.stack",
                    description: Text("Senza almeno una categoria non si può creare un piatto: è la prima cosa da fare."))
            }
        }
        .emNotice($avviso)
        .navigationTitle("Categorie")
        .toolbar {
            RefreshButton(isLoading: caricamento) { Task { await carica() } }
            ToolbarItem(placement: .primaryAction) {
                Button("Nuova categoria", systemImage: "plus") { nuova = true }
            }
        }
        .sheet(isPresented: $nuova) {
            NavigationStack { scheda(nil) }
        }
        .sheet(item: $inModifica) { categoria in
            NavigationStack { scheda(categoria) }
        }
        .onChange(of: nuova) { _, aperto in if !aperto { Task { await carica() } } }
        .onChange(of: inModifica == nil) { _, chiuso in
            if chiuso { Task { await carica() } }
        }
        .task { await carica() }
    }

    private func quantiPiatti(_ categoria: MenuCategory) -> Int {
        piatti.count { $0.categoryId == categoria.id }
    }

    @ViewBuilder
    private func scheda(_ categoria: MenuCategory?) -> some View {
        CategoriaSchedaView(client: client, categoria: categoria,
                            piattiDentro: categoria.map(quantiPiatti) ?? 0)
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        do {
            categorie = try await repo.categories()
            piatti = try await repo.items()
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}

private struct CategoriaSchedaView: View {
    let client: SupabaseClient
    let categoria: MenuCategory?
    /// Quanti piatti la citano: decide se si può cancellare.
    let piattiDentro: Int

    @State private var nome: String
    @State private var ordine: Int
    @State private var avviso: EMNoticeState?
    @State private var inCorso = false
    @Environment(\.dismiss) private var dismiss

    init(client: SupabaseClient, categoria: MenuCategory?, piattiDentro: Int) {
        self.client = client
        self.categoria = categoria
        self.piattiDentro = piattiDentro
        _nome = State(initialValue: categoria?.name ?? "")
        _ordine = State(initialValue: categoria?.sort ?? 0)
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $nome)
                Stepper("Ordine \(ordine)", value: $ordine, in: 0...99)
            } footer: {
                Text("L'ordine decide come le categorie si susseguono in presa comanda: le prime sono quelle che si toccano di più.")
            }

            if categoria != nil {
                Section {
                    Button(role: .destructive) { Task { await elimina() } } label: {
                        Label("Elimina categoria", systemImage: "trash")
                    }
                    .disabled(inCorso || piattiDentro > 0)
                } footer: {
                    // Il vincolo è del database (`menu_items.category_id` è not
                    // null e senza cascata): dirlo prima evita di far premere un
                    // pulsante che risponderà di no.
                    Text(piattiDentro > 0
                         ? "Ci sono \(piattiDentro) piatti dentro: spostali in un'altra categoria prima, o resterebbero senza."
                         : "Non ci sono piatti dentro: si può eliminare.")
                }
            }

            if let avviso { Section { EMNotice(avviso) } }

            Section {
                EMButton(inCorso ? "Attendere…" : "Salva") { Task { await salva() } }
                    .disabled(inCorso || nome.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .navigationTitle(categoria == nil ? "Nuova categoria" : "Categoria")
    }

    private func salva() async {
        inCorso = true; defer { inCorso = false }
        do {
            _ = try await MenuRepository(client: client).saveCategory(
                MenuCategory(id: categoria?.id ?? UUID(),
                             name: nome.trimmingCharacters(in: .whitespaces),
                             sort: ordine))
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }

    private func elimina() async {
        guard let categoria else { return }
        inCorso = true; defer { inCorso = false }
        do {
            try await MenuRepository(client: client).deleteCategory(id: categoria.id)
            dismiss()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}
