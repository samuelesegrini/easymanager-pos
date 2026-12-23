public import EMReservations
public import Foundation
public import SwiftUI
import EMDesignSystem
#if DEBUG
// Le preview usano le fixture pubbliche del prodotto di test.
internal import EMReservationsTesting
#endif

/// L'agenda del giorno: si sceglie la data, si vedono le prenotazioni per fascia,
/// e da lì si conferma, si segna un no show o si fa accomodare il cliente.
public struct AgendaView: View {
    @State private var model: ReservationsModel
    @State private var editing: Reservation?
    @State private var creatingNew = false

    public init(data: any ReservationsData, staffID: UUID?) {
        _model = State(initialValue: ReservationsModel(data: data, staffID: staffID))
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
                            .emTapTarget(.riga, allargaInLarghezza: true)
                            .contentShape(.rect)
                            .onTapGesture { editing = r }
                            .swipeActions(edge: .leading) {
                                // Chi ha disdetto non si accomoda: prima la si
                                // riconferma, e il tavolo si ricontrolla.
                                if r.status != .disdetta {
                                    Button("Accomoda", systemImage: "figure.seated.side") {
                                        Task { await model.seat(r.id) }
                                    }.tint(EMPalette.accento(.quiete))
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button("No show", systemImage: "person.slash", role: .destructive) {
                                    Task { await model.setStatus(r.id, .noShow) }
                                }
                                // Chi è già a tavola non disdice.
                                if r.status == .attesa || r.status == .confermata {
                                    Button("Disdetta", systemImage: "calendar.badge.minus") {
                                        Task { await model.setStatus(r.id, .disdetta) }
                                    }.tint(EMPalette.accento(.neutro))
                                }
                                Button("Conferma", systemImage: "checkmark") {
                                    Task { await model.setStatus(r.id, .confermata) }
                                }.tint(EMPalette.accento(.programmato))
                            }
                    }
                }
            }
            if let err = model.lastError {
                Section { EMNotice(EMNoticeState(.errore, err)) }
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
        .refreshable { await model.refresh() }
        .task {
            await model.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await model.refresh()
            }
        }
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
                        .strikethrough(reservation.status == .disdetta)
                    // Da dove arriva: una prenotazione di portale non si tratta come
                    // una telefonata — il cliente non lo richiami tu, e il tavolo
                    // arriva senza assegnazione.
                    if let portale = reservation.externalSource {
                        Text(portale.capitalized)
                            .font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(EMPalette.fondo(.neutro), in: .capsule)
                            .foregroundStyle(EMPalette.accento(.neutro))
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
                EMStatusBadge(EMStatus(reservation: reservation.status), size: .compatto)
            }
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
