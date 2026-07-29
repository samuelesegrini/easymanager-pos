import SwiftUI
import EMCore
import EMDesignSystem

/// La mappa della sala: una griglia di tavoli per la sala selezionata.
///
/// Mostra il selettore di sala (solo con più di una sala), la griglia dei tavoli
/// colorati per stato di occupazione e un riepilogo degli occupati. Legge tutto
/// da un ``FloorPlanModel`` e notifica il tavolo toccato al chiamante.
public struct FloorPlanView: View {
    let model: FloorPlanModel
    let onSelectTable: (TableStatus) -> Void

    /// Crea la mappa della sala.
    /// - Parameters:
    ///   - model: Lo stato osservabile di sale e tavoli.
    ///   - onSelectTable: Chiamata con il `TableStatus` del tavolo toccato.
    public init(model: FloorPlanModel,
                onSelectTable: @escaping (TableStatus) -> Void) {
        self.model = model
        self.onSelectTable = onSelectTable
    }

    public var body: some View {
        VStack(spacing: 12) {
            if model.rooms.count > 1 {
                Picker("Sala", selection: Binding(
                    get: { model.selectedRoom?.id },
                    set: { id in model.selectedRoom = model.rooms.first { $0.id == id } }
                )) {
                    ForEach(model.rooms) { room in
                        Text(room.name).tag(Optional(room.id))
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
            }

            if let room = model.selectedRoom {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 140), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(model.tables(in: room.id)) { table in
                            Button { onSelectTable(table) } label: { tile(table) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding()
                }
                Text("\(model.occupiedCount(in: room.id)) occupati su \(model.tables(in: room.id).count)",
                     bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                // Il testo va cercato nel bundle del pacchetto: `.module`. Senza,
                // SwiftUI guarda in `Bundle.main` e mostra la chiave grezza.
                ContentUnavailableView(String(localized: "Nessuna sala configurata", bundle: .module),
                                       systemImage: "square.grid.2x2")
            }

            if let error = model.lastError {
                Text(error).font(.caption).foregroundStyle(.orange).padding(.horizontal)
            }
        }
    }

    /// Il colore del tavolo. La precedenza è occupato > prenotato > libero: un
    /// tavolo in servizio resta arancione anche se ha una prenotazione più tardi,
    /// altrimenti la sala perderebbe di vista chi sta mangiando adesso.
    private func tint(_ table: TableStatus) -> Color {
        if table.occupied { return .orange }
        if table.reservedAt != nil { return .blue }
        return .green
    }

    private func tile(_ table: TableStatus) -> some View {
        let color = tint(table)
        return VStack(spacing: 6) {
            Text(table.name).font(.title2.bold())
            Text("\(table.seats) posti", bundle: .module).font(.caption)
            if table.occupied {
                Label(String(localized: "\(table.covers ?? 0) coperti", bundle: .module),
                      systemImage: "person.2.fill")
                    .font(.caption2)
            }
            // Il ritorno della cucina: quanti piatti aspettano al passe. Sta sopra
            // tutto il resto perché è l'unica informazione che chiede un'azione
            // immediata al cameriere.
            if table.readyCount > 0 {
                Label(String(localized: "\(table.readyCount) al passe", bundle: .module),
                      systemImage: "bell.badge.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.blue, in: .capsule)
            }
            if !table.occupied, let reservedAt = table.reservedAt {
                Label(reservedAt.formatted(date: .omitted, time: .shortened),
                      systemImage: "calendar.badge.clock")
                    .font(.caption2)
                if let name = table.reservedName {
                    Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(color.opacity(table.occupied ? 0.25 : 0.18))
        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(color, lineWidth: 2)
        }
    }
}

#if DEBUG
@MainActor
private func previewModel(rooms: [Room], tables: [TableStatus],
                          error: String? = nil) -> FloorPlanModel {
    let model = FloorPlanModel()
    model.apply(rooms: rooms, tables: tables)
    model.lastError = error
    return model
}

#Preview("Sala mista") {
    FloorPlanView(model: previewModel(rooms: [.previewSala], tables: TableStatus.previewMix)) { _ in }
}

// Più di una sala: qui compare il Picker segmentato, che con una sala sola resta nascosto.
#Preview("Due sale") {
    FloorPlanView(model: previewModel(
        rooms: [.previewSala, .previewDehors],
        tables: TableStatus.previewMix + [.preview("D1", seats: 2, occupied: true,
                                                    room: Room.previewDehors.id)])) { _ in }
}

// Nessun dato: deve uscire il ContentUnavailableView, non una griglia vuota muta.
#Preview("Nessuna sala") {
    FloorPlanView(model: FloorPlanModel()) { _ in }
}

// Errore di rete con tavoli già a schermo: la riga arancione non deve mangiarsi la griglia.
#Preview("Errore di rete") {
    FloorPlanView(model: previewModel(rooms: [.previewSala], tables: TableStatus.previewMix,
                                      error: "Sala non aggiornata: rete assente")) { _ in }
}
#endif
