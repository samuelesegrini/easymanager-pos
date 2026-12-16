import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// Il registro dei corrispettivi di un periodo: una riga per giornata, il
/// totale, e il CSV per il commercialista.
struct PeriodoReportView: View {
    @State private var model: PeriodoReportModel
    @Environment(\.dismiss) private var dismiss

    init(data: any ReportData) {
        _model = State(wrappedValue: PeriodoReportModel(data: data))
    }

    var body: some View {
        List {
            Section {
                DatePicker("Dal", selection: $model.dal, displayedComponents: .date)
                DatePicker("Al", selection: $model.al, in: ...Date(), displayedComponents: .date)
            } footer: {
                if !model.periodoValido {
                    Text("Il periodo va da una data a una successiva, per al massimo un anno.")
                }
            }
            if let errore = model.errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
            if !model.giorni.isEmpty {
                Section("Totale") {
                    LabeledContent("Venduto") { EMMoneyText(cents: model.totaleVenduto, stile: .totale) }
                    LabeledContent("Incassato") { EMMoneyText(cents: model.totaleIncassato, stile: .totale) }
                }
                Section("Giornate") {
                    ForEach(model.giorni) { giorno in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(giorno.day, format: .dateTime.weekday(.abbreviated).day().month())
                                .font(.headline)
                            HStack {
                                Text("Venduto")
                                EMMoneyText(cents: giorno.soldCents)
                                Spacer()
                                Text("Incassato")
                                EMMoneyText(cents: giorno.collectedCents)
                            }
                            .font(.footnote)
                            Text("\(giorno.bills) conti, \(giorno.covers) coperti")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .overlay {
            if model.giorni.isEmpty && !model.caricamento && model.errore == nil {
                ContentUnavailableView("Nessuna giornata", systemImage: "calendar",
                    description: Text("In questo periodo non ci sono conti chiusi né incassi."))
            }
        }
        .navigationTitle("Corrispettivi")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Chiudi") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: model.csv, preview: SharePreview(model.csv.nome)) {
                    Label("Esporta CSV", systemImage: "square.and.arrow.up")
                }
                .disabled(model.giorni.isEmpty)
            }
        }
        .task(id: [model.dal, model.al]) { await model.carica() }
    }
}

#if DEBUG
#Preview("Corrispettivi") {
    NavigationStack { PeriodoReportView(data: PreviewReportData()) }
}
#endif
