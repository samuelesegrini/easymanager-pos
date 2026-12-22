import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// Il diario delle integrazioni: cosa è arrivato dai portali, cosa è fallito e
/// perché, i piatti dei portali da legare al menù e il pulsante per riprovare.
///
/// Un'integrazione riceve per definizione cose che non controlli — un piatto non
/// mappato, un payload cambiato senza preavviso. Senza una finestra come questa il
/// primo segnale sarebbe un cliente che reclama un ordine mai arrivato in cucina.
struct IntegrazioniView: View {
    @State private var model: IntegrazioniModel

    init(integrations: any IntegrationLogData, menu: any MenuAdminData) {
        _model = State(wrappedValue: IntegrazioniModel(data: integrations, menu: menu))
    }

    var body: some View {
        List {
            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.informazione, avviso)) }
            }
            if !model.daMappare.isEmpty {
                Section {
                    ForEach(model.daMappare) { codice in
                        RigaDaMappare(codice: codice, piatti: model.piatti) { piatto in
                            Task { await model.mappa(codice, a: piatto) }
                        }
                    }
                } header: {
                    Label("Piatti dei portali da mappare", systemImage: "link.badge.plus")
                        .foregroundStyle(EMPalette.accento(.attesa))
                } footer: {
                    Text("Scegli il piatto del menù: gli ordini che lo aspettavano vengono riprovati subito.")
                }
            }
            if !model.falliti.isEmpty {
                Section {
                    ForEach(model.falliti) { event in
                        row(event)
                            .swipeActions {
                                Button("Riprova", systemImage: "arrow.clockwise") {
                                    Task { await model.riprova(event) }
                                }
                            }
                    }
                } header: {
                    Label("\(model.falliti.count) da controllare", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(EMPalette.accento(.urgenza))
                } footer: {
                    Text("Scorri un evento per riprovarlo. Gli eventi arrivati prima della 0.3 non hanno la richiesta registrata: vanno reinviati dal portale.")
                }
            }
            Section("Ultimi eventi") {
                ForEach(model.eventi) { event in row(event) }
            }
        }
        .overlay {
            if model.eventi.isEmpty && !model.caricamento {
                ContentUnavailableView("Nessun evento",
                    systemImage: "antenna.radiowaves.left.and.right",
                    description: Text("Quando i portali inizieranno a mandare ordini o prenotazioni, li vedrai qui."))
            }
        }
        .navigationTitle("Integrazioni")
        .toolbar { RefreshButton(isLoading: model.caricamento) { Task { await model.carica() } } }
        .task { await model.carica() }
    }

    @ViewBuilder
    private func row(_ event: IntegrationEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(event.source.capitalized).font(.headline)
                Text(event.kind).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if model.inRiprova.contains(event.id) {
                    ProgressView()
                } else {
                    Text(event.receivedAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Text(event.externalId).font(.caption2).monospaced().foregroundStyle(.secondary)
            if let error = event.error {
                Text(error).font(.caption).foregroundStyle(EMPalette.accento(.urgenza))
            } else if event.isPending {
                Text("In lavorazione").font(.caption).foregroundStyle(EMPalette.accento(.attesa))
            }
        }
    }
}

/// Un codice del portale e il menù per sceglierne il piatto.
private struct RigaDaMappare: View {
    let codice: ExternalItemToMap
    let piatti: [MenuItem]
    let scegli: (MenuItem) -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(codice.externalName ?? codice.externalRef).font(.headline)
                Text("\(codice.source.capitalized) · \(codice.externalRef) · \(codice.eventi) ordini in attesa")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu("Mappa") {
                ForEach(piatti) { piatto in
                    Button(piatto.name) { scegli(piatto) }
                }
            }
            .disabled(piatti.isEmpty)
        }
    }
}

#if DEBUG
#Preview("Integrazioni") {
    NavigationStack {
        IntegrazioniView(integrations: AppData.preview.integrationLog, menu: AppData.preview.menuAdmin)
    }
}
#endif
