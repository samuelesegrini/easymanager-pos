import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// Quando si prenota, quanto si resta e la pagina con cui il cliente fa da solo.
/// Si apre dall'agenda, solo per l'admin.
struct RegolePrenotazioniView: View {
    @State private var model: RegolePrenotazioniModel
    @State private var nuovaChiusura = Date()
    @Environment(\.dismiss) private var dismiss

    init(data: any BookingRulesData) {
        _model = State(wrappedValue: RegolePrenotazioniModel(data: data))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let avviso = model.avviso {
                    Section { EMNotice(EMNoticeState(.errore, avviso)) }
                }
                if model.caricate {
                    pagina
                    orari
                    durate
                    chiusure
                }
            }
            .navigationTitle("Orari e pagina")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            await model.salva()
                            if model.salvate { dismiss() }
                        }
                    }
                    .disabled(!model.caricate || model.salvataggio || model.problema != nil)
                }
            }
            .overlay {
                if model.caricamento { ProgressView() }
            }
            .task { await model.carica() }
        }
    }

    private var pagina: some View {
        Section {
            Toggle("Prenotazioni dalla pagina", isOn: $model.regole.onlineEnabled)
            TextField("Nome del locale", text: $model.regole.venueName)
            TextField("Telefono del locale", text: $model.regole.venuePhone)
                .keyboardType(.phonePad)
            TextField("Indirizzo", text: $model.regole.venueAddress)
            if model.regole.onlineEnabled {
                Stepper("Gruppi fino a \(model.regole.onlineMaxParty) persone",
                        value: $model.regole.onlineMaxParty, in: 1...50)
                Toggle("Limita i coperti della pagina", isOn: Binding {
                    model.regole.onlineMaxCovers != nil
                } set: {
                    model.regole.onlineMaxCovers = $0 ? 20 : nil
                })
                if let limite = model.regole.onlineMaxCovers {
                    Stepper("\(limite) coperti insieme", value: Binding { limite } set: {
                        model.regole.onlineMaxCovers = $0
                    }, in: 1...999)
                }
                Picker("Preavviso", selection: $model.regole.onlineNoticeMinutes) {
                    ForEach(scelte([0, 60, 120, 240, 1440], model.regole.onlineNoticeMinutes), id: \.self) {
                        Text(Duration.seconds($0 * 60), format: .units(allowed: [.days, .hours, .minutes]))
                    }
                }
                Picker("Si prenota fino a", selection: $model.regole.onlineDaysAhead) {
                    ForEach(scelte([14, 30, 60, 90, 180], model.regole.onlineDaysAhead), id: \.self) {
                        Text("\($0) giorni prima")
                    }
                }
                Picker("Un orario ogni", selection: $model.regole.slotMinutes) {
                    ForEach([15, 30, 60], id: \.self) { Text("\($0) minuti") }
                }
            }
            if let problema = model.problema {
                EMNotice(EMNoticeState(.avviso, problema))
            }
        } header: {
            Text("Pagina")
        } footer: {
            Text("Il cliente sceglie fra gli orari liberi, e la prenotazione entra in agenda già confermata e senza tavolo. Per chi supera il numero di persone resta il telefono.")
        }
    }

    private var orari: some View {
        Section {
            ForEach($model.fasce) { $fascia in
                VStack(alignment: .leading, spacing: 12) {
                    GiorniDellaSettimana(scelti: $fascia.giorni)
                    DatePicker("Prima prenotazione", selection: ora($fascia.prima),
                               displayedComponents: .hourAndMinute)
                    DatePicker("Ultima prenotazione", selection: ora($fascia.ultima),
                               displayedComponents: .hourAndMinute)
                }
                .padding(.vertical, 4)
            }
            .onDelete { model.fasce.remove(atOffsets: $0) }
            Button("Aggiungi una fascia", systemImage: "plus") { model.aggiungiFascia() }
        } header: {
            Text("Orari di servizio")
        } footer: {
            Text("Gli orari in cui si comincia a mangiare. In agenda si prenota comunque a qualsiasi ora.")
        }
    }

    private var durate: some View {
        Section {
            ForEach($model.durate) { $durata in
                VStack(alignment: .leading) {
                    if durata.daCoperti == 1 {
                        Text("Per tutti")
                    } else {
                        Stepper("Da \(durata.daCoperti) persone", value: $durata.daCoperti, in: 2...50)
                    }
                    Stepper("\(durata.minuti) minuti", value: $durata.minuti, in: 30...480, step: 15)
                }
                .deleteDisabled(durata.daCoperti == 1)
            }
            .onDelete { model.togliDurate($0) }
            Button("Aggiungi una durata", systemImage: "plus") { model.aggiungiDurata() }
        } header: {
            Text("Quanto resta un tavolo")
        } footer: {
            Text("Decide quando i posti tornano liberi, sulla pagina e nelle prenotazioni nuove dell'agenda.")
        }
    }

    private var chiusure: some View {
        Section("Giorni di chiusura") {
            ForEach(model.regole.closedDays, id: \.self) { giorno in
                Text(RegolePrenotazioniModel.data(giorno)?
                    .formatted(date: .complete, time: .omitted) ?? giorno)
            }
            .onDelete { model.regole.closedDays.remove(atOffsets: $0) }
            HStack {
                DatePicker("Giorno", selection: $nuovaChiusura, in: Date()..., displayedComponents: .date)
                Button("Aggiungi") { model.aggiungiChiusura(nuovaChiusura) }
                    .buttonStyle(.bordered)
            }
        }
    }

    /// Le scelte del menu, con dentro il valore salvato anche se non è fra quelle.
    private func scelte(_ solite: [Int], _ attuale: Int) -> [Int] {
        Set(solite + [attuale]).sorted()
    }

    /// I minuti dalla mezzanotte, come li vuole un `DatePicker`.
    private func ora(_ minuti: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minuti.wrappedValue / 60,
                                  minute: minuti.wrappedValue % 60, second: 0, of: Date()) ?? Date()
        } set: {
            let parti = Calendar.current.dateComponents([.hour, .minute], from: $0)
            minuti.wrappedValue = (parti.hour ?? 0) * 60 + (parti.minute ?? 0)
        }
    }
}

/// I sette giorni, da lunedì, ognuno acceso o spento.
private struct GiorniDellaSettimana: View {
    @Binding var scelti: Set<Int>

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { giorno in
                // Il calendario di sistema conta da domenica.
                let nome = Calendar.current.weekdaySymbols[giorno % 7]
                Toggle(isOn: Binding { scelti.contains(giorno) } set: {
                    if $0 { scelti.insert(giorno) } else { scelti.remove(giorno) }
                }) {
                    Text(Calendar.current.shortWeekdaySymbols[giorno % 7])
                        .font(.footnote)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .toggleStyle(.button)
                .accessibilityLabel(nome)
            }
        }
    }
}

/// Il pulsante che apre orari e pagina dall'agenda, solo dove si può scrivere.
struct RegolePrenotazioniButton: ViewModifier {
    let data: any BookingRulesData
    let visibile: Bool
    @State private var aperta = false

    func body(content: Content) -> some View {
        if visibile {
            content
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Orari e pagina", systemImage: "globe") { aperta = true }
                    }
                }
                .sheet(isPresented: $aperta) { RegolePrenotazioniView(data: data) }
        } else {
            content
        }
    }
}

#if DEBUG
#Preview("Orari e pagina") {
    RegolePrenotazioniView(data: PreviewBookingRulesData())
}
#endif
