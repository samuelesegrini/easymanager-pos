import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem

/// Il diario delle integrazioni: cosa è arrivato dai portali, cosa è fallito e perché.
///
/// Un'integrazione riceve per definizione cose che non controlli — un piatto non
/// mappato, un payload cambiato senza preavviso. Senza una finestra come questa il
/// primo segnale sarebbe un cliente che reclama un ordine mai arrivato in cucina.
struct IntegrazioniView: View {
    let integrations: any IntegrationLogData
    @State private var events: [IntegrationEvent] = []
    @State private var caricamento = false

    private var failed: [IntegrationEvent] { events.filter(\.isFailed) }

    var body: some View {
        List {
            if !failed.isEmpty {
                Section {
                    ForEach(failed) { event in row(event) }
                } header: {
                    Label("\(failed.count) da controllare", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(EMPalette.accento(.urgenza))
                }
            }
            Section("Ultimi eventi") {
                ForEach(events) { event in row(event) }
            }
        }
        .overlay {
            if events.isEmpty && !caricamento {
                ContentUnavailableView("Nessun evento",
                    systemImage: "antenna.radiowaves.left.and.right",
                    description: Text("Quando i portali inizieranno a mandare ordini o prenotazioni, li vedrai qui."))
            }
        }
        .navigationTitle("Integrazioni")
        .toolbar { RefreshButton(isLoading: caricamento) { Task { await carica() } } }
        .task { await carica() }
    }

    @ViewBuilder
    private func row(_ event: IntegrationEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(event.source.capitalized).font(.headline)
                Text(event.kind).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(event.receivedAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            Text(event.externalId).font(.caption2).monospaced().foregroundStyle(.secondary)
            if let error = event.error {
                Text(error).font(.caption).foregroundStyle(EMPalette.accento(.urgenza))
            } else if event.isPending {
                Text("In lavorazione").font(.caption).foregroundStyle(EMPalette.accento(.attesa))
            }
        }
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        // Se la lettura fallisce si tiene l'elenco attuale: azzerarlo a ogni avviso
        // di rete toglierebbe dagli occhi gli errori che si stanno guardando.
        if let recent = try? await integrations.recent(limit: 50) {
            events = recent
        }
    }
}

#if DEBUG
#Preview("Integrazioni") {
    NavigationStack {
        IntegrazioniView(integrations: AppData.preview.integrationLog)
    }
}
#endif
