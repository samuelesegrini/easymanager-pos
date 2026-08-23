import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// Il coperto per sala: quanto si addebita a persona in ciascuna sala.
///
/// Sta nella sezione Menù perché il coperto è un prezzo, e perché è lì che il
/// titolare va quando deve toccare quanto costa qualcosa. Zero significa
/// «nessun coperto» e non lascia traccia nel conto.
///
/// La tariffa si congela sull'ordine al momento dell'apertura: cambiarla qui
/// non tocca i tavoli già seduti, solo quelli che si apriranno dopo.
struct CopertoSaleView: View {
    let floor: any FloorAdminData

    @State private var model: CopertoSaleModel

    init(floor: any FloorAdminData) {
        self.floor = floor
        _model = State(wrappedValue: CopertoSaleModel(floor: floor))
    }

    var body: some View {
        List {
            Section {
                ForEach(model.sale) { sala in
                    RigaCoperto(room: sala) { nuovo in
                        await model.salva(sala: sala, centesimi: nuovo)
                    } onCounterChange: { banco in
                        await model.salvaBanco(sala: sala, isBanco: banco)
                    }
                }
            } header: {
                Text("Coperto per sala", bundle: .main)
            } footer: {
                Text("Si applica ai tavoli aperti da ora in poi: i conti già aperti tengono la tariffa con cui sono nati. Una sala di banco non compare sulla mappa: i suoi tavoli sono gli slot dove la cassa parcheggia gli scontrini.",
                     bundle: .main)
            }

            if let errore = model.avviso {
                Section {
                    EMNotice(EMNoticeState(.errore, errore))
                }
            }
        }
        .navigationTitle(Text("Coperto", bundle: .main))
        .task { await model.carica() }
        .overlay { if model.caricamento && model.sale.isEmpty { ProgressView() } }
        .overlay {
            if !model.caricamento && model.sale.isEmpty {
                ContentUnavailableView(
                    String(localized: "Nessuna sala configurata", bundle: .main),
                    systemImage: "square.grid.2x2")
            }
        }
    }
}

/// Una riga di sala col suo coperto in euro.
private struct RigaCoperto: View {
    let room: Room
    let onCommit: (Int) async -> Void
    let onCounterChange: (Bool) async -> Void
    @State private var euro: Decimal = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            campoCoperto
            Toggle(isOn: Binding(get: { room.isCounter },
                                 set: { banco in Task { await onCounterChange(banco) } })) {
                Text("Sala banco", bundle: .main).font(.subheadline)
            }
        }
    }

    private var campoCoperto: some View {
        LabeledContent(room.name) {
            HStack {
                // L'utente digita euro, il modello conserva centesimi interi.
                TextField(String(localized: "Coperto", bundle: .main),
                          value: $euro, format: .currency(code: "EUR"))
                    .multilineTextAlignment(.trailing)
                    .labelsHidden()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif

                // Il tastierino decimale di iOS non ha il tasto Invio, quindi
                // `onSubmit` non si attiverebbe mai: senza questo bottone il
                // valore digitato non partirebbe e la schermata sembrerebbe
                // funzionare senza salvare niente.
                Button {
                    Task { await onCommit(Money(euro: euro).cents) }
                } label: {
                    Label(String(localized: "Salva", bundle: .main),
                          systemImage: "checkmark.circle.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .disabled(Money(euro: euro).cents == room.coverChargeCents)
            }
        }
        .onAppear { euro = Money(cents: room.coverChargeCents).euro }
    }

}
