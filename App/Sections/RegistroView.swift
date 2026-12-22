import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// Il registro delle azioni sensibili, per il titolare: chi ha fatto cosa, e
/// quando. Lo scrive il database e non si corregge.
struct RegistroView: View {
    @State private var model: RegistroModel

    init(data: any ActionLogData) {
        _model = State(wrappedValue: RegistroModel(data: data))
    }

    var body: some View {
        List {
            Section {
                DatePicker("Giornata", selection: $model.giorno, in: ...Date(),
                           displayedComponents: .date)
                Toggle("Mostra entrate e PIN sbagliati", isOn: $model.mostraAccessi)
            }
            if let errore = model.errore {
                Section { EMNotice(EMNoticeState(.errore, errore)) }
            }
            if model.pinErrati >= 3 {
                Section {
                    EMNotice(EMNoticeState(.avviso, String(
                        localized: "\(model.pinErrati) PIN sbagliati in questa giornata.")))
                }
            }
            Section {
                ForEach(model.visibili) { RigaRegistro(voce: $0) }
            } footer: {
                Text("La persona è quella entrata con il PIN sulla postazione, non quella che la schermata dichiarava. Il registro non si modifica né si cancella.")
            }
        }
        .overlay {
            if model.visibili.isEmpty && !model.caricamento && model.errore == nil {
                ContentUnavailableView("Niente da segnalare", systemImage: "checkmark.shield",
                    description: Text("In questa giornata non ci sono azioni sensibili."))
            }
        }
        .navigationTitle("Registro")
        .toolbar { RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } } }
        .task(id: model.giorno) { await model.carica() }
    }
}

private struct RigaRegistro: View {
    let voce: ActionLogEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: RegistroModel.simbolo(voce.action))
                .foregroundStyle(EMPalette.accento(RegistroModel.ruolo(voce.action)))
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(RegistroModel.titolo(voce.action)).font(.headline)
                Text(voce.staffName ?? String(localized: "Senza persona"))
                    .font(.subheadline)
                if let dettaglio = dettaglio {
                    Text(dettaglio).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(voce.at, format: .dateTime.hour().minute())
                    .font(.subheadline).monospacedDigit()
                if let cents = voce.amountCents {
                    EMMoneyText(cents: cents)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var dettaglio: String? {
        let parti = [
            voce.detail["motivo"],
            voce.detail["piatto"].map { piatto in
                voce.detail["quantita"].map { "\($0)x \(piatto)" } ?? piatto
            },
            voce.detail["da"].flatMap { da in
                voce.detail["a"].map { String(localized: "da \(da) a \($0)") }
            },
            voce.detail["punti"].map { String(localized: "\($0) punti") },
            voce.stationRole.map { String(localized: "postazione \($0)") },
        ].compactMap { $0 }
        return parti.isEmpty ? nil : parti.joined(separator: " · ")
    }
}

#if DEBUG
#Preview("Registro") {
    NavigationStack { RegistroView(data: PreviewActionLogData()) }
}
#endif
