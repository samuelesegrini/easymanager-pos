public import EMReservations
import SwiftUI
import EMDesignSystem

/// L'editor di una prenotazione: nome, telefono, orario, coperti, tavolo, note.
///
/// Il conflitto di tavolo si segnala **prima** di salvare, come cortesia; se
/// l'operatore prova lo stesso, è il database a rifiutare e il messaggio arriva
/// da lì. Nessuna delle due strade permette una doppia prenotazione.
struct ReservationEditor: View {
    let model: ReservationsModel
    let existing: Reservation?

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var startsAt = Date()
    @State private var durationHours = 2.0
    /// La durata l'ha scelta l'operatore: cambiare i coperti non la tocca più.
    @State private var durationChosen = false
    @State private var covers = 2
    @State private var tableId: UUID?
    @State private var note = ""
    @State private var saving = false

    private var endsAt: Date { startsAt.addingTimeInterval(durationHours * 3600) }

    /// La prenotazione com'è adesso nell'editor, per il controllo di conflitto.
    private var candidate: Reservation {
        Reservation(id: existing?.id ?? UUID(), customerName: name, phone: phone,
                    startsAt: startsAt, endsAt: endsAt, covers: covers,
                    tableId: tableId, tableName: nil,
                    status: existing?.status ?? .attesa, note: note,
                    customerId: existing?.customerId, orderId: existing?.orderId)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Cliente") {
                    TextField("Nome", text: $name)
                    TextField("Telefono", text: $phone)
                }
                Section("Quando") {
                    DatePicker("Inizio", selection: $startsAt)
                    Stepper("Durata \(durationHours, format: .number) h",
                            value: Binding { durationHours } set: {
                                durationHours = $0
                                durationChosen = true
                            }, in: 0.5...8, step: 0.5)
                    Stepper("\(covers) coperti", value: $covers, in: 1...30)
                        .onChange(of: covers) { proposeDuration() }
                }
                Section("Tavolo") {
                    Picker("Tavolo", selection: $tableId) {
                        Text("Da assegnare").tag(UUID?.none)
                        ForEach(model.tables) { t in
                            Text("\(t.name) · \(t.seats) posti").tag(UUID?.some(t.tableId))
                        }
                    }
                    if let clash = model.conflictPreview(for: candidate) {
                        EMNotice(EMNoticeState(.avviso, String(
                            localized: "Si accavalla con \(clash.customerName) delle \(clash.startsAt.formatted(date: .omitted, time: .shortened))",
                            bundle: .module)))
                    }
                }
                Section("Note") {
                    TextField("Note", text: $note, axis: .vertical)
                }
                if let err = model.lastError {
                    Section { EMNotice(EMNoticeState(.errore, err)) }
                }
            }
            .navigationTitle(existing == nil ? "Nuova prenotazione" : "Prenotazione")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { Task { await save() } }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
            .task {
                guard let existing else {
                    // Nuova: parte dal giorno in agenda, alle 20:00, orario da cena.
                    startsAt = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0,
                                                     of: model.day) ?? model.day
                    proposeDuration()
                    return
                }
                durationChosen = true
                name = existing.customerName
                phone = existing.phone ?? ""
                startsAt = existing.startsAt
                durationHours = existing.endsAt.timeIntervalSince(existing.startsAt) / 3600
                covers = existing.covers
                tableId = existing.tableId
                note = existing.note ?? ""
            }
        }
    }

    private func proposeDuration() {
        guard !durationChosen else { return }
        durationHours = Double(model.stays.minutes(covers: covers)) / 60
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let ok = await model.save(
            id: existing?.id,
            customerName: name.trimmingCharacters(in: .whitespaces),
            phone: phone.isEmpty ? nil : phone,
            startsAt: startsAt, endsAt: endsAt, covers: covers,
            tableId: tableId, note: note.isEmpty ? nil : note,
            customerId: existing?.customerId)
        if ok { dismiss() }   // se il DB rifiuta si resta qui, col motivo a schermo
    }
}
