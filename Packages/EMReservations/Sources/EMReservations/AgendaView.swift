import SwiftUI
import EMCore

/// L'agenda del giorno: si sceglie la data, si vedono le prenotazioni per fascia,
/// e da lì si conferma, si segna un no show o si fa accomodare il cliente.
public struct AgendaView: View {
    @State private var model: ReservationsModel
    @State private var editing: Reservation?
    @State private var creatingNew = false

    public init(client: SupabaseClient, staffId: UUID?) {
        _model = State(initialValue: ReservationsModel(client: client, staffId: staffId))
    }

    public var body: some View {
        List {
            Section {
                DatePicker("Giorno", selection: $model.day, displayedComponents: .date)
            }
            ForEach(model.agenda(), id: \.slot) { fascia in
                Section(fascia.slot.formatted(date: .omitted, time: .shortened)) {
                    if fascia.items.isEmpty {
                        Text("Libero").foregroundStyle(.secondary).font(.footnote)
                    }
                    ForEach(fascia.items) { r in
                        ReservationRow(reservation: r)
                            .contentShape(.rect)
                            .onTapGesture { editing = r }
                            .swipeActions(edge: .leading) {
                                Button("Accomoda", systemImage: "figure.seated.side") {
                                    Task { await model.seat(r.id) }
                                }.tint(.green)
                            }
                            .swipeActions(edge: .trailing) {
                                Button("No show", systemImage: "person.slash", role: .destructive) {
                                    Task { await model.setStatus(r.id, .noShow) }
                                }
                                Button("Conferma", systemImage: "checkmark") {
                                    Task { await model.setStatus(r.id, .confermata) }
                                }.tint(.blue)
                            }
                    }
                }
            }
            if let err = model.lastError {
                Section { Text(err).font(.footnote).foregroundStyle(.red) }
            }
        }
        .overlay {
            if model.reservations.isEmpty && !model.isLoading {
                ContentUnavailableView("Nessuna prenotazione",
                                       systemImage: "calendar",
                                       description: Text("Per questo giorno non c'è ancora nulla."))
            }
        }
        .navigationTitle("Agenda")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Nuova", systemImage: "plus") { creatingNew = true }
            }
        }
        .sheet(isPresented: $creatingNew) {
            ReservationEditor(model: model, existing: nil)
        }
        .sheet(item: $editing) { r in
            ReservationEditor(model: model, existing: r)
        }
        .task { await model.load() }
    }
}

/// Una riga d'agenda: orario, nome, coperti, tavolo e stato.
struct ReservationRow: View {
    let reservation: Reservation

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(reservation.customerName).font(.headline)
                    // Da dove arriva: una prenotazione di portale non si tratta come
                    // una telefonata — il cliente non lo richiami tu, e il tavolo
                    // arriva senza assegnazione.
                    if let portale = reservation.externalSource {
                        Text(portale.capitalized)
                            .font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.secondary.opacity(0.2), in: .capsule)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(reservation.covers) coperti · \(reservation.tableName.map { "tavolo \($0)" } ?? "tavolo da assegnare")")
                    .font(.caption).foregroundStyle(.secondary)
                if let note = reservation.note, !note.isEmpty {
                    Text(note).font(.caption).italic().foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(reservation.startsAt.formatted(date: .omitted, time: .shortened))
                    .monospacedDigit()
                Text(label(for: reservation.status))
                    .font(.caption2)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(color(for: reservation.status).opacity(0.2), in: .capsule)
                    .foregroundStyle(color(for: reservation.status))
            }
        }
    }

    private func color(for status: ReservationStatus) -> Color {
        switch status {
        case .attesa: .orange
        case .confermata: .blue
        case .arrivata: .green
        case .noShow: .red
        }
    }

    /// L'etichetta dello stato, tradotta. Sta qui e non in `EMCore` perché è testo
    /// da mostrare: il catalogo di stringhe vive nel pacchetto che disegna.
    private func label(for status: ReservationStatus) -> LocalizedStringKey {
        switch status {
        case .attesa: "In attesa"
        case .confermata: "Confermata"
        case .arrivata: "Arrivata"
        case .noShow: "No show"
        }
    }
}

#if DEBUG
#Preview("Riga agenda") {
    List {
        ForEach(Reservation.previewSera) { ReservationRow(reservation: $0) }
    }
}
#endif
