import SwiftUI
import EMDesignSystem

/// Il limite di coperti prenotabili nello stesso momento, per l'admin.
///
/// Si apre dall'agenda. Le prenotazioni dei portali entrano anche oltre il
/// limite: il portale le ha già confermate al cliente, e rifiutarle qui
/// vorrebbe dire scoprirlo quando arriva alla porta.
struct CapienzaView: View {
    @State private var model: CapienzaModel
    @Environment(\.dismiss) private var dismiss

    init(data: any ReservationCapacityData) {
        _model = State(wrappedValue: CapienzaModel(data: data))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let avviso = model.avviso {
                    Section { EMNotice(EMNoticeState(.errore, avviso)) }
                }
                Section {
                    Toggle("Limita i coperti prenotabili", isOn: $model.limitata)
                    if model.limitata {
                        Stepper(value: $model.coperti, in: 1...999) {
                            LabeledContent("Coperti alla volta") {
                                Text(model.coperti, format: .number).monospacedDigit()
                            }
                        }
                    }
                } footer: {
                    Text("Conta i coperti delle prenotazioni che si sovrappongono nello stesso orario. Le prenotazioni dai portali entrano comunque: sono già confermate al cliente.")
                }
            }
            .disabled(model.caricamento)
            .navigationTitle("Capienza")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            await model.salva()
                            if model.salvata { dismiss() }
                        }
                    }
                    .disabled(!model.valida || model.salvataggio || model.caricamento)
                }
            }
            .task { await model.carica() }
        }
    }
}

/// Il pulsante che apre la capienza dall'agenda, solo dove si può scrivere.
struct CapienzaButton: ViewModifier {
    let data: any ReservationCapacityData
    let visibile: Bool
    @State private var aperta = false

    func body(content: Content) -> some View {
        if visibile {
            content
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Capienza", systemImage: "person.3.sequence") { aperta = true }
                    }
                }
                .sheet(isPresented: $aperta) { CapienzaView(data: data) }
        } else {
            content
        }
    }
}

#if DEBUG
#Preview("Capienza") {
    CapienzaView(data: PreviewReservationCapacityData())
}
#endif
