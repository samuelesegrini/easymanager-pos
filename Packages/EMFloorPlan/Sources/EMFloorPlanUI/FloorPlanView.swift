public import EMFloorPlan
public import SwiftUI
internal import EMDesignSystem
#if DEBUG
// Le preview usano le fixture pubbliche del prodotto di test.
internal import EMFloorPlanTesting
#endif

/// La mappa della sala: una griglia di tavoli per la sala selezionata.
///
/// Mostra il selettore di sala (solo con più di una sala), la griglia dei tavoli
/// colorati per stato di occupazione e un riepilogo degli occupati. Legge tutto
/// da un `FloorPlanModel` e notifica il tavolo toccato al chiamante.
public struct FloorPlanView: View {
    let model: FloorPlanModel
    let onSelectTable: (FloorTable) -> Void

    /// Crea la mappa della sala.
    /// - Parameters:
    ///   - model: Lo stato osservabile di sale e tavoli.
    ///   - onSelectTable: Chiamata con il `FloorTable` del tavolo toccato.
    public init(model: FloorPlanModel,
                onSelectTable: @escaping (FloorTable) -> Void) {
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

            if let error = model.lastFailure.map(Self.testo) ?? model.lastError {
                EMNotice(EMNoticeState(.errore, error)).padding(.horizontal)
            }
        }
    }

    /// Un guasto come lo legge chi serve, senza il nome interno dell'errore.
    static func testo(_ failure: FloorPlanDataFailure) -> String {
        switch failure {
        case .unauthenticated:
            String(localized: "Postazione scollegata: la sala non si aggiorna finché non la ricolleghi.", bundle: .module)
        case .invalidConfiguration:
            String(localized: "La sala non si aggiorna: controlla la configurazione della postazione.", bundle: .module)
        case .unavailable, .cancelled, .backend:
            String(localized: "La sala non si aggiorna: i tavoli potrebbero essere cambiati.", bundle: .module)
        }
    }

    private func tile(_ table: FloorTable) -> some View {
        let stato = EMStatus(table: table)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                EMStatusBadge(stato, size: .compatto)
                Text(table.name).font(.title2.bold())
            }
            Text("\(table.seats) posti", bundle: .module).font(.caption)
            if table.occupied {
                Label(String(localized: "\(table.covers ?? 0) coperti", bundle: .module),
                      systemImage: "person.2.fill")
                    .font(.caption2)
            }
            // Il conteggio del passe sta dentro lo stato, non sopra: la piastrella
            // e' gia' tutta del colore del richiamo, e una capsula in piu' era il
            // secondo segnale che competeva col primo.
            if table.readyCount > 0 {
                Text("\(table.readyCount) al passe", bundle: .module)
                    .font(.caption.bold())
            }
            if table.occupied, table.billRequestedAt != nil {
                Text("Conto chiesto", bundle: .module)
                    .font(.caption.bold())
            }
            if !table.occupied, table.cleaningSince != nil {
                Text("Da pulire", bundle: .module)
                    .font(.caption.bold())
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
        .foregroundStyle(EMPalette.suFondo)
        .emTapTarget(.primario, allargaInLarghezza: true)
        .frame(minHeight: 96)
        .background(EMPalette.fondo(stato.role),
                    in: RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
        .overlay {
            RoundedRectangle(cornerRadius: EMTheme.cornerRadius)
                .stroke(EMPalette.accento(stato.role), lineWidth: 2)
        }
        // Prima la piastrella si leggeva come stringhe scollegate, con lo stato
        // codificato solo nel colore -- cioe' invisibile al lettore.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Tavolo \(table.name)", bundle: .module))
        .accessibilityValue(Text(stato.label))
    }
}

#if DEBUG
@MainActor
private func previewModel(rooms: [Room], tables: [FloorTable],
                          error: String? = nil) -> FloorPlanModel {
    let model = FloorPlanModel()
    model.apply(rooms: rooms, tables: tables)
    model.lastError = error
    return model
}

#Preview("Sala mista") {
    FloorPlanView(model: previewModel(rooms: [.previewSala], tables: FloorTable.previewMix)) { _ in }
}

// Più di una sala: qui compare il Picker segmentato, che con una sala sola resta nascosto.
#Preview("Due sale") {
    FloorPlanView(model: previewModel(
        rooms: [.previewSala, .previewDehors],
        tables: FloorTable.previewMix + [.preview("D1", seats: 2, occupied: true,
                                                    room: Room.previewDehors.id)])) { _ in }
}

// Nessun dato: deve uscire il ContentUnavailableView, non una griglia vuota muta.
#Preview("Nessuna sala") {
    FloorPlanView(model: FloorPlanModel()) { _ in }
}

// Errore di rete con tavoli già a schermo: la riga arancione non deve mangiarsi la griglia.
#Preview("Errore di rete") {
    FloorPlanView(model: previewModel(rooms: [.previewSala], tables: FloorTable.previewMix,
                                      error: "Sala non aggiornata: rete assente")) { _ in }
}
#endif
