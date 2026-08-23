import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La composizione di un piatto: i gruppi di scelta e le loro opzioni.
///
/// Si apre dalla scheda del piatto, perché è una proprietà di quel piatto e non
/// un'entità che vive per conto suo. Un piatto senza gruppi è un piatto normale:
/// questa schermata non lo trasforma finché non si aggiunge il primo gruppo.
///
/// La cardinalità è ciò che rende lo stesso meccanismo capace di fare sia il
/// menù di lavoro (una scelta obbligatoria per gruppo) sia il poke (da uno a
/// cinque ingredienti dallo stesso gruppo).
struct ComboEditorView: View {
    let piatti: [MenuItem]
    private let item: MenuItem

    @State private var model: ComboEditorModel

    init(menu: any MenuAdminData, item: MenuItem, piatti: [MenuItem]) {
        self.piatti = piatti
        self.item = item
        _model = State(wrappedValue: ComboEditorModel(menu: menu, item: item))
    }

    var body: some View {
        List {
            ForEach(model.gruppi) { gruppo in
                Section {
                    ForEach(model.opzioni(di: gruppo)) { opzione in
                        HStack {
                            Text(nome(opzione.menuItemId))
                            Spacer()
                            Text(opzione.priceDeltaCents == 0
                                 ? String(localized: "compreso")
                                 : "+ \(EMMoneyFormat.testo(cents: opzione.priceDeltaCents))")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .onDelete { indici in
                        let delGruppo = model.opzioni(di: gruppo)
                        Task { await model.elimina(opzioni: indici.map { delGruppo[$0].id }) }
                    }
                    Menu("Aggiungi opzione") {
                        // Un piatto non può essere opzione di se stesso: sarebbe
                        // un menù che contiene se stesso.
                        ForEach(piatti.filter { $0.id != item.id }) { piatto in
                            Button(piatto.name) { Task { await model.aggiungi(piatto, a: gruppo) } }
                        }
                    }
                    Stepper("Minimo \(gruppo.minChoices)",
                            value: binding(gruppo, minimo: true),
                            in: 0...max(1, gruppo.maxChoices))
                    Stepper("Massimo \(gruppo.maxChoices)",
                            value: binding(gruppo, minimo: false),
                            in: max(1, gruppo.minChoices)...10)
                } header: {
                    Text(gruppo.name)
                } footer: {
                    Text(gruppo.regola)
                }
            }
            .onDelete { indici in
                Task { await model.elimina(gruppi: indici.map { model.gruppi[$0].id }) }
            }

            Section {
                Button("Nuovo gruppo", systemImage: "plus") { Task { await model.nuovoGruppo() } }
            }
            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .overlay {
            if model.gruppi.isEmpty && !model.caricamento {
                ContentUnavailableView(
                    "Piatto semplice", systemImage: "square.stack.3d.up.slash",
                    description: Text("Aggiungi un gruppo per farne un menù composto: un menù di lavoro, una piadina, un poke."))
            }
        }
        .navigationTitle(item.name)
        .task { await model.carica() }
    }

    private func nome(_ id: UUID) -> String {
        piatti.first { $0.id == id }?.name ?? String(localized: "piatto rimosso")
    }

    /// Un binding che salva a ogni scatto dello stepper.
    ///
    /// La schermata è di configurazione, non di servizio: aspettare un bottone
    /// «Salva» qui vorrebbe dire perdere le modifiche uscendo.
    private func binding(_ gruppo: ComboGroup, minimo: Bool) -> Binding<Int> {
        Binding(
            get: { minimo ? gruppo.minChoices : gruppo.maxChoices },
            set: { nuovo in
                let aggiornato = ComboGroup(
                    id: gruppo.id, menuItemId: gruppo.menuItemId, name: gruppo.name,
                    minChoices: minimo ? nuovo : gruppo.minChoices,
                    maxChoices: minimo ? gruppo.maxChoices : nuovo,
                    sort: gruppo.sort)
                Task { await model.salva(aggiornato) }
            })
    }
}
