import SwiftUI
import EMCore
import EMDesignSystem
import EMFloorPlanManager

/// Le comande aperte: i tavoli occupati, con i coperti e da quanto sono aperti.
///
/// Sola lettura sulla vista `table_status` (la stessa della sala), filtrata sugli
/// occupati. Se la rete non risponde tiene la lista attuale, non la azzera.
struct ComandeAperteView: View {
    let client: SupabaseClient
    @State private var tables: [TableStatus] = []
    @State private var loading = false
    @State private var newestFirst = true

    init(client: SupabaseClient, tables: [TableStatus] = []) {
        self.client = client
        _tables = State(initialValue: tables)
    }

    private var shown: [TableStatus] {
        newestFirst
            ? tables.sorted { ($0.openedAt ?? .distantPast) > ($1.openedAt ?? .distantPast) }
            : tables.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var totalCovers: Int { tables.reduce(0) { $0 + ($1.covers ?? 0) } }

    var body: some View {
        List(shown) { table in
            let stato = EMStatus(table: table)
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
            if tables.isEmpty {
                ContentUnavailableView("Nessuna comanda aperta", systemImage: "checkmark.circle")
            }
        }
        .navigationTitle("Comande")
        .toolbar {
            RefreshButton(isLoading: loading) { Task { await load() } }
            // Un gruppo Liquid Glass separato dal refresh: lo split lo fa il ToolbarSpacer.
            ToolbarSpacer(.fixed, placement: .topBarLeading)
            ToolbarItem(placement: .topBarLeading) {
                Button(newestFirst ? "Per apertura" : "Per nome",
                       systemImage: "arrow.up.arrow.down") { newestFirst.toggle() }
            }
            // Riepilogo a colpo d'occhio in fondo, comodo col pollice su iPhone.
            ToolbarItem(placement: .bottomBar) {
                Text("\(tables.count) tavoli · \(totalCovers) coperti")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let all = try? await TableRepository(client: client).tableStatus() {
            tables = all.filter(\.occupied)
        }
    }
}

#if DEBUG
#Preview("Comande aperte") {
    NavigationStack {
        ComandeAperteView(
            client: AppModel.preview(.needsSetup).client,
            tables: [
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
        ComandeAperteView(client: AppModel.preview(.needsSetup).client)
    }
}
#endif
