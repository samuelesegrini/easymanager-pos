import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMFloorPlan
import EMFloorPlanUI

/// Le comande aperte: i tavoli occupati, con i coperti e da quanto sono aperti.
///
/// Sola lettura sulla vista `table_status` (la stessa della sala), filtrata sugli
/// occupati. Se la rete non risponde tiene la lista attuale, non la azzera.
struct ComandeAperteView: View {
    let tables: any FloorAdminData
    @State private var statuses: [TableStatus] = []
    @State private var caricamento = false
    @State private var newestFirst = true

    init(tables: any FloorAdminData, statuses: [TableStatus] = []) {
        self.tables = tables
        _statuses = State(initialValue: statuses)
    }

    private var shown: [TableStatus] {
        newestFirst
            ? statuses.sorted { ($0.openedAt ?? .distantPast) > ($1.openedAt ?? .distantPast) }
            : statuses.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var totalCovers: Int { statuses.reduce(0) { $0 + ($1.covers ?? 0) } }

    var body: some View {
        List(shown) { table in
            // Lo stesso vocabolario della mappa: la riga dice ciò che dice il tavolo.
            let stato = EMStatus(table: FloorTable(table))
            HStack {
                EMStatusBadge(stato, size: .riga)
                VStack(alignment: .leading, spacing: 2) {
                    Text(table.name).font(.headline)
                    if let covers = table.covers {
                        Text("\(covers) coperti").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let openedAt = table.openedAt {
                    Text(openedAt, style: .relative).font(.caption).foregroundStyle(.secondary)
                }
            }
            .emTapTarget(.riga, allargaInLarghezza: true)
            // Il tempo di apertura e i coperti si leggevano come frammenti
            // scollegati: qui diventano una riga sola, con lo stato come valore.
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text(stato.label))
        }
        .overlay {
            if statuses.isEmpty {
                ContentUnavailableView("Nessuna comanda aperta", systemImage: "checkmark.circle")
            }
        }
        .navigationTitle("Comande")
        .toolbar {
            RefreshButton(isLoading: caricamento) { Task { await carica() } }
            // Un gruppo Liquid Glass separato dal refresh: lo split lo fa il ToolbarSpacer.
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                Button(newestFirst ? "Per apertura" : "Per nome",
                       systemImage: "arrow.up.arrow.down") { newestFirst.toggle() }
            }
            // Riepilogo a colpo d'occhio in fondo, comodo col pollice su iPhone.
            ToolbarItem(placement: .bottomBar) {
                Text("\(statuses.count) tavoli · \(totalCovers) coperti")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        if let all = try? await tables.openTables() {
            statuses = all.filter(\.occupied)
        }
    }
}

#if DEBUG
#Preview("Comande aperte") {
    NavigationStack {
        ComandeAperteView(
            tables: AppData.preview.floor,
            statuses: [
                TableStatus(tableId: UUID(), roomId: UUID(), name: "12", seats: 4,
                            posX: 0, posY: 0, shape: "square", orderId: UUID(),
                            covers: 3, openedAt: Date().addingTimeInterval(-1800), occupied: true),
                TableStatus(tableId: UUID(), roomId: UUID(), name: "Bancone", seats: 2,
                            posX: 0, posY: 0, shape: "round", orderId: UUID(),
                            covers: 2, openedAt: Date().addingTimeInterval(-600), occupied: true),
            ])
    }
}

#Preview("Comande — nessuna") {
    NavigationStack {
        ComandeAperteView(tables: AppData.preview.floor)
    }
}
#endif
