import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// Le categorie del menù: Antipasti, Primi, Bevande.
///
/// Non esistevano affatto come schermata — né per crearle né per cancellarle —
/// e `saveCategory` era nel repository senza chiamanti. Il guaio non è di
/// completezza: `MenuListView` disabilita «Nuovo piatto» quando non ci sono
/// categorie, quindi **su un'installazione vuota non si poteva creare niente**.
/// La prima categoria arrivava da `seed.sql`.
struct CategorieView: View {
    let menu: any MenuAdminData

    @State private var model: CategorieModel
    @State private var inModifica: MenuCategory?
    @State private var nuova = false

    init(menu: any MenuAdminData) {
        self.menu = menu
        _model = State(wrappedValue: CategorieModel(menu: menu))
    }


    var body: some View {
        List {
            ForEach(model.categorie) { categoria in
                Button { inModifica = categoria } label: {
                    LabeledContent(categoria.name) {
                        Text("\(model.quantiPiatti(in: categoria)) piatti")
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .emTapTarget(.riga, allargaInLarghezza: true)
            }
        }
        .overlay {
            if model.categorie.isEmpty && !model.caricamento {
                ContentUnavailableView(
                    "Nessuna categoria", systemImage: "square.stack",
                    description: Text("Senza almeno una categoria non si può creare un piatto: è la prima cosa da fare."))
            }
        }
        .emNotice($model.avviso)
        .navigationTitle("Categorie")
        .toolbar {
            RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } }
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
        .onChange(of: nuova) { _, aperto in if !aperto { Task { await model.carica() } } }
        .onChange(of: inModifica == nil) { _, chiuso in
            if chiuso { Task { await model.carica() } }
        }
        .task { await model.carica() }
    }

    private func quantiPiatti(_ categoria: MenuCategory) -> Int {
        model.quantiPiatti(in: categoria)
    }

    @ViewBuilder
    private func scheda(_ categoria: MenuCategory?) -> some View {
        CategoriaSchedaView(menu: menu, categoria: categoria,
                            piattiDentro: categoria.map(quantiPiatti) ?? 0)
    }
}

private struct CategoriaSchedaView: View {
    /// Quanti piatti la citano: decide se si può cancellare.
    let piattiDentro: Int

    @State private var model: CategoriaSchedaModel
    @Environment(\.dismiss) private var dismiss

    init(menu: any MenuAdminData, categoria: MenuCategory?, piattiDentro: Int) {
        self.piattiDentro = piattiDentro
        _model = State(wrappedValue: CategoriaSchedaModel(menu: menu, categoria: categoria))
    }

    var body: some View {
        Form {
            Section {
                TextField("Nome", text: $model.nome)
                Stepper("Ordine \(model.ordine)", value: $model.ordine, in: 0...99)
            } footer: {
                Text("L'ordine decide come le categorie si susseguono in presa comanda: le prime sono quelle che si toccano di più.")
            }

            if model.esistente {
                Section {
                    Button(role: .destructive) { Task { await model.elimina() } } label: {
                        Label("Elimina categoria", systemImage: "trash")
                    }
                    .disabled(model.inCorso || piattiDentro > 0)
                } footer: {
                    // Il vincolo è del database (`menu_items.category_id` è not
                    // null e senza cascata): dirlo prima evita di far premere un
                    // pulsante che risponderà di no.
                    Text(piattiDentro > 0
                         ? "Ci sono \(piattiDentro) piatti dentro: spostali in un'altra categoria prima, o resterebbero senza."
                         : "Non ci sono piatti dentro: si può eliminare.")
                }
            }

            if let avviso = model.avviso { Section { EMNotice(avviso) } }

            Section {
                EMButton(model.inCorso ? "Attendere…" : "Salva") { Task { await model.salva() } }
                    .disabled(!model.puoSalvare)
            }
        }
        .navigationTitle(model.esistente ? "Categoria" : "Nuova categoria")
        .onChange(of: model.chiusa) { _, chiusa in if chiusa { dismiss() } }
    }
}
