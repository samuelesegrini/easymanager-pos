import Charts
import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// I numeri della giornata, per la cassa e il titolare.
///
/// Prende il posto dell'«Incasso di oggi»: in cima venduto e incassato, che
/// sono due numeri diversi e vanno letti insieme; sotto la serata per ora, per
/// metodo, per piatto, per cameriere, e i tempi della cucina. Le frecce
/// sfogliano le giornate; il periodo e il CSV sono in toolbar.
struct ReportView: View {
    let data: any ReportData
    @State private var model: ReportModel
    @State private var periodoAperto = false

    init(data: any ReportData, report: DayReport? = nil) {
        self.data = data
        _model = State(wrappedValue: ReportModel(data: data, report: report))
    }

    var body: some View {
        List {
            if let errore = model.errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
            if let report = model.report {
                RiepilogoGiornata(report: report)
                if !report.byHour.isEmpty {
                    Section("Venduto per ora") { GraficoOrario(ore: report.byHour) }
                }
                if !report.byMethod.isEmpty {
                    Section {
                        ForEach(report.byMethod, id: \.method) { metodo in
                            RigaValore(titolo: ReportCSV.nome(metodo.method),
                                       dettaglio: String(localized: "\(metodo.movements) pagamenti"),
                                       cents: metodo.totalCents)
                        }
                    } header: {
                        Text("Incasso per metodo")
                    } footer: {
                        Text("I buoni pasto si contano per la distinta all'emittente.")
                    }
                }
                if !report.topItems.isEmpty {
                    Section("Piatti che rendono di più") {
                        ForEach(report.topItems, id: \.name) { piatto in
                            RigaValore(titolo: piatto.name,
                                       dettaglio: String(localized: "\(piatto.pieces) pezzi"),
                                       cents: piatto.soldCents)
                        }
                    }
                }
                if !report.waiters.isEmpty {
                    Section("Camerieri") {
                        ForEach(report.waiters, id: \.name) { persona in
                            RigaValore(titolo: persona.name ?? String(localized: "Banco e portali"),
                                       dettaglio: String(localized: "\(persona.bills) conti, \(persona.covers) coperti"),
                                       cents: persona.soldCents)
                        }
                    }
                }
                if !report.prepTimes.isEmpty {
                    Section("Tempi della cucina") {
                        ForEach(report.prepTimes, id: \.department) { TempiReparto(tempi: $0) }
                    }
                }
            }
        }
        .overlay {
            if model.report == nil && model.caricamento { ProgressView() }
        }
        .navigationTitle(model.report.map { Text($0.day, format: .dateTime.weekday(.wide).day().month(.wide)) }
                         ?? Text("Report"))
        .toolbar {
            RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Giorno prima", systemImage: "chevron.left") {
                    Task { await model.sposta(giorni: -1) }
                }
                Button("Giorno dopo", systemImage: "chevron.right") {
                    Task { await model.sposta(giorni: 1) }
                }
                .disabled(model.eOggi)
                if let csv = model.csv {
                    ShareLink(item: csv, preview: SharePreview(csv.nome)) {
                        Label("Esporta CSV", systemImage: "square.and.arrow.up")
                    }
                }
                Button("Periodo", systemImage: "calendar") { periodoAperto = true }
            }
        }
        .sheet(isPresented: $periodoAperto) {
            NavigationStack { PeriodoReportView(data: data) }
        }
        .task { await model.carica() }
    }
}

/// Venduto e incassato in grande, il confronto con la settimana prima, e le
/// voci che spiegano la differenza.
private struct RiepilogoGiornata: View {
    let report: DayReport

    var body: some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 16) {
                GridRow {
                    Cifra(titolo: "Venduto", cents: report.soldCents,
                          variazione: ReportModel.variazione(report.soldCents, report.previousWeek?.soldCents))
                    Cifra(titolo: "Incassato", cents: report.collectedCents,
                          variazione: ReportModel.variazione(report.collectedCents,
                                                             report.previousWeek?.collectedCents))
                }
                GridRow {
                    Conteggio(titolo: "Conti", valore: report.bills)
                    Conteggio(titolo: "Coperti", valore: report.covers)
                }
            }
            .padding(.vertical, 8)
            if let medio = report.averageBillCents {
                RigaValore(titolo: String(localized: "Scontrino medio"), dettaglio: nil, cents: medio)
            }
            RigaValore(titolo: String(localized: "Sconti"), dettaglio: nil, cents: report.discountsCents)
            RigaValore(titolo: String(localized: "Mance"), dettaglio: nil, cents: report.tipsCents)
            RigaValore(titolo: String(localized: "Resi"), dettaglio: nil, cents: report.refundsCents)
        } footer: {
            if let prima = report.previousWeek {
                Text("Confronto con \(prima.day, format: .dateTime.weekday(.wide).day().month()).")
            } else {
                Text("Venduto è quel che è uscito dalla cucina, incassato quel che è entrato in cassa: un sospeso li fa divergere.")
            }
        }
    }
}

private struct Cifra: View {
    let titolo: LocalizedStringKey
    let cents: Int
    let variazione: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titolo).font(.subheadline).foregroundStyle(.secondary)
            EMMoneyText(cents: cents, stile: .totale)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            if let variazione {
                Label(variazione.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())),
                      systemImage: variazione >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.footnote)
                    .foregroundStyle(EMPalette.accento(variazione >= 0 ? .quiete : .attesa))
                    .accessibilityLabel(Text("Rispetto alla settimana prima: \(variazione.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())))"))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct Conteggio: View {
    let titolo: LocalizedStringKey
    let valore: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titolo).font(.subheadline).foregroundStyle(.secondary)
            Text(valore, format: .number).font(.title2.bold()).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

private struct RigaValore: View {
    let titolo: String
    let dettaglio: String?
    let cents: Int

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(titolo)
                if let dettaglio {
                    Text(dettaglio).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            EMMoneyText(cents: cents)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Il venduto per ora: dice a che ora entra il secondo cameriere.
private struct GraficoOrario: View {
    let ore: [HourSales]

    var body: some View {
        Chart(ore, id: \.hour) { ora in
            BarMark(x: .value("Ora", ora.hour),
                    y: .value("Venduto", Double(ora.soldCents) / 100))
                .foregroundStyle(EMPalette.accento(.corso))
        }
        .chartXScale(domain: (ore.map(\.hour).min() ?? 0)...((ore.map(\.hour).max() ?? 23) + 1))
        .chartXAxis {
            AxisMarks(values: ore.map(\.hour)) { valore in
                AxisValueLabel { Text("\(valore.as(Int.self) ?? 0)") }
            }
        }
        .frame(height: 180)
        .padding(.vertical, 8)
        .accessibilityLabel(Text("Venduto per ora"))
    }
}

private struct TempiReparto: View {
    let tempi: PrepTime

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tempi.department.capitalized).font(.headline)
            HStack(spacing: 16) {
                if let attesa = tempi.waitSeconds {
                    Text("Attesa \(Duration.seconds(attesa), format: .units(allowed: [.minutes], width: .abbreviated))")
                }
                if let massima = tempi.maxWaitSeconds {
                    Text("Massima \(Duration.seconds(massima), format: .units(allowed: [.minutes], width: .abbreviated))")
                }
                Text("\(tempi.lines) righe")
            }
            .font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Report") {
    NavigationStack {
        ReportView(data: PreviewReportData(), report: .preview())
    }
}

#Preview("Report non raggiungibile") {
    NavigationStack {
        ReportView(data: PreviewReportData(failure: .unavailable(nil)))
    }
}
#endif
