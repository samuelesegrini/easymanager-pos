import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMFloorPlan
import EMFloorPlanUI
import EMOrderTaking

/// Le comande aperte: i tavoli occupati, con i coperti e da quanto sono aperti.
///
/// Legge la vista `table_status` (la stessa della sala), filtrata sugli occupati;
/// un tocco apre la comanda, dove si storna e si sposta. Se la rete non risponde
/// tiene la lista attuale, non la azzera.
struct ComandeAperteView: View {
    let tables: any FloorAdminData
    let register: any RegisterData
    let delivery: OrderDelivery
    let hardware: any HardwareAdminData
    let preconto: any PrecontoData
    let staff: Staff
    @State private var aperta: TableStatus?
    @State private var esito: String?
    @State private var statuses: [TableStatus] = []
    @State private var caricamento = false
    @State private var newestFirst = true

    init(
        tables: any FloorAdminData,
        register: any RegisterData,
        delivery: OrderDelivery,
        hardware: any HardwareAdminData,
        preconto: any PrecontoData,
        staff: Staff,
        statuses: [TableStatus] = []
    ) {
        self.tables = tables
        self.register = register
        self.delivery = delivery
        self.hardware = hardware
        self.preconto = preconto
        self.staff = staff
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
            Button { aperta = table } label: {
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
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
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
        .navigationDestination(item: $aperta) { table in
            ComandaView(model: ComandaModel(
                tavolo: table, staff: staff, register: register, floor: tables,
                inCoda: { [delivery] in try? await delivery.pendingCount() },
                carta: .live(devices: hardware)
            ), preconto: PrecontoModel(data: preconto, devices: hardware)) { messaggio in
                esito = messaggio
                aperta = nil
                Task { await carica() }
            }
        }
        .alert("Tavolo aggiornato", isPresented: Binding(
            get: { esito != nil }, set: { if !$0 { esito = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(esito ?? "")
        }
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
            register: AppData.preview.register,
            delivery: AppModel.preview(.needsSetup).orderDelivery,
            hardware: AppData.preview.hardware,
            preconto: AppData.preview.preconto,
            staff: .previewMario,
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
        ComandeAperteView(
            tables: AppData.preview.floor,
            register: AppData.preview.register,
            delivery: AppModel.preview(.needsSetup).orderDelivery,
            hardware: AppData.preview.hardware,
            preconto: AppData.preview.preconto,
            staff: .previewMario)
    }
}
#endif
