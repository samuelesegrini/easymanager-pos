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
                Picker("Vista", selection: $model.vista) {
                    Text("Giornate").tag(PeriodoReportModel.Vista.giornate)
                    Text("Aliquote").tag(PeriodoReportModel.Vista.aliquote)
                }
                .pickerStyle(.segmented)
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
            if model.vista == .aliquote { aliquote }
            if model.vista == .giornate, !model.giorni.isEmpty {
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
            if model.vuoto && !model.caricamento && model.errore == nil {
                ContentUnavailableView("Nessuna giornata", systemImage: "calendar",
                    description: Text(model.vista == .giornate
                        ? "In questo periodo non ci sono conti chiusi né incassi."
                        : "In questo periodo non ci sono documenti."))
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
                .disabled(model.vuoto)
            }
        }
        .task(id: [model.dal, model.al]) { await model.carica() }
    }

    @ViewBuilder
    private var aliquote: some View {
        if !model.aliquote.isEmpty {
            Section {
                ForEach(model.totaliAliquote) { riga($0) }
            } header: {
                Text("Totale")
            } footer: {
                if model.totaliAliquote.contains(where: { $0.toRegularizeCents > 0 }) {
                    Text("Ci sono vendite ancora da regolarizzare: si trovano in Documenti.")
                }
            }
            ForEach(giornate, id: \.self) { giorno in
                Section {
                    ForEach(model.aliquote.filter { $0.day == giorno }) { riga($0) }
                } header: {
                    Text(giorno, format: .dateTime.weekday(.abbreviated).day().month())
                }
            }
        }
    }

    private var giornate: [Date] { Set(model.aliquote.map(\.day)).sorted() }

    private func riga(_ voce: VATDay) -> some View {
        LabeledContent {
            EMMoneyText(cents: voce.netCents)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                if let aliquota = voce.rate {
                    Text("IVA \(ReportCSV.aliquota(aliquota))%")
                } else {
                    Text("Aliquota non nota")
                }
                Group {
                    if let imponibile = voce.taxableCents, let imposta = voce.vatCents {
                        Text("Imponibile \(EMMoneyFormat.testo(cents: imponibile)), IVA \(EMMoneyFormat.testo(cents: imposta))")
                    }
                    if voce.refundsCents > 0 {
                        Text("Resi \(EMMoneyFormat.testo(cents: voce.refundsCents))")
                    }
                    if voce.toRegularizeCents > 0 {
                        Text("Da regolarizzare \(EMMoneyFormat.testo(cents: voce.toRegularizeCents))")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}

#if DEBUG
#Preview("Corrispettivi") {
    NavigationStack { PeriodoReportView(data: PreviewReportData()) }
}
#endif
