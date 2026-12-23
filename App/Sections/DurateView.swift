import SwiftUI
import EMDesignSystem

/// Le durate dei tavoli, per l'admin. Le usano la lista d'attesa, per dire
/// quando si libera un tavolo, e l'agenda, per le prenotazioni nuove.
struct DurateView: View {
    @State private var model: DurateModel
    @Environment(\.dismiss) private var dismiss

    init(data: any ServizioData) {
        _model = State(wrappedValue: DurateModel(data: data))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let avviso = model.avviso {
                    Section { EMNotice(EMNoticeState(.errore, avviso)) }
                }
                ForEach($model.fasce) { $fascia in
                    Section(fascia.titolo) {
                        Toggle("Decido io", isOn: $fascia.aMano)
                        if fascia.aMano {
                            Stepper(value: $fascia.minuti, in: 30...480, step: 15) {
                                LabeledContent("Durata", value: DurateModel.durata(fascia.minuti))
                            }
                        } else {
                            Text(model.misura(fascia)).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {} footer: {
                    Text("La durata misurata è il tempo entro cui si alzano tre tavoli su quattro, dai conti chiusi negli ultimi novanta giorni. Con meno di \(DurateModel.contiMinimi) conti si usano due ore.")
                }
            }
            .disabled(model.caricamento || model.salvataggio)
            .navigationTitle("Durata dei tavoli")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            await model.salva()
                            if model.finito { dismiss() }
                        }
                    }
                    .disabled(model.fasce.isEmpty || model.salvataggio || model.caricamento)
                }
            }
            .task { await model.carica() }
        }
    }
}

#if DEBUG
#Preview("Durate") {
    DurateView(data: PreviewServizioData())
}
#endif
