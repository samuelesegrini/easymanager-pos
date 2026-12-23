import Foundation
import Observation
import SwiftUI
import EMCoreDomain
import EMDesignSystem

@Observable
@MainActor
final class FoglioServizioModel {
    var giorno: Date
    private(set) var foglio: FoglioServizio?
    private(set) var locale = ""
    private(set) var caricamento = false
    var avviso: String?

    private let data: any ServizioData
    private let preconto: any PrecontoData

    init(data: any ServizioData, preconto: any PrecontoData, giorno: Date = Date()) {
        self.data = data
        self.preconto = preconto
        // Aperto all'una di notte, il foglio è ancora quello della sera.
        self.giorno = FoglioServizio.giornata(di: giorno).da
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        let chiesto = giorno
        // Il selettore dà un'ora qualunque del giorno scelto: a mezzogiorno è
        // sicuramente quel giorno.
        let mezzogiorno = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: chiesto) ?? chiesto
        let (da, a) = FoglioServizio.giornata(di: mezzogiorno)
        do {
            let righe = try await data.foglio(da: da, a: a)
            // Nel frattempo si è scelto un altro giorno: questa lettura è vecchia.
            guard chiesto == giorno else { return }
            foglio = FoglioServizio(arrivi: righe)
            avviso = nil
        } catch {
            guard chiesto == giorno else { return }
            foglio = nil
            avviso = error.displayMessage
        }
        if locale.isEmpty { locale = (try? await preconto.impostazioni())?.name ?? "" }
    }

    var html: String? {
        foglio.map { Fogli.servizio($0, giorno: giorno, locale: locale) }
    }
}

/// Il foglio del servizio: chi arriva, le allergie, gli abituali, i tavoli da
/// preparare. Si guarda prima di aprire, e si stampa.
struct FoglioServizioView: View {
    @State private var model: FoglioServizioModel
    @Environment(\.dismiss) private var dismiss

    init(data: any ServizioData, preconto: any PrecontoData) {
        _model = State(wrappedValue: FoglioServizioModel(data: data, preconto: preconto))
    }

    var body: some View {
        NavigationStack {
            List {
                if let avviso = model.avviso {
                    Section { EMNotice(EMNoticeState(.errore, avviso)) }
                }
                Section {
                    DatePicker("Giorno", selection: $model.giorno, displayedComponents: .date)
                    if let foglio = model.foglio {
                        LabeledContent("Prenotazioni", value: foglio.arrivi.count, format: .number)
                        LabeledContent("Coperti", value: foglio.coperti, format: .number)
                        if foglio.senzaTavolo > 0 {
                            LabeledContent("Senza tavolo", value: foglio.senzaTavolo, format: .number)
                        }
                    }
                }
                if let foglio = model.foglio {
                    if !foglio.conAllergie.isEmpty {
                        Section("Allergie") {
                            ForEach(foglio.conAllergie) { riga in
                                EMNotice(EMNoticeState(.avviso,
                                    "\(riga.customerName), \(FoglioServizio.tavolo(riga)): \(riga.allergies ?? "")"))
                            }
                        }
                    }
                    Section("Arrivi") {
                        if foglio.arrivi.isEmpty {
                            Text("Nessuna prenotazione").foregroundStyle(.secondary)
                        }
                        ForEach(foglio.arrivi) { arrivo($0) }
                    }
                }
            }
            .navigationTitle("Foglio del servizio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Stampa", systemImage: "printer") {
                        guard let html = model.html else { return }
                        if !Stampa.foglio(html, nome: String(localized: "Foglio del servizio")) {
                            model.avviso = String(localized: "Da questo dispositivo non si può stampare.")
                        }
                    }
                    .disabled(model.foglio?.arrivi.isEmpty != false)
                }
            }
            .refreshable { await model.carica() }
            .task(id: model.giorno) { await model.carica() }
        }
    }

    private func arrivo(_ riga: ServiceSheetRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(riga.startsAt, format: .dateTime.hour().minute()).monospacedDigit()
                Text(riga.customerName).font(.headline)
                Spacer()
                Text("\(riga.covers) coperti").foregroundStyle(.secondary)
            }
            Text("Tavolo: \(FoglioServizio.tavolo(riga))").font(.subheadline)
            ForEach([FoglioServizio.etichette(riga).joined(separator: ", "),
                     riga.note ?? "", riga.profileNote ?? ""].filter { !$0.isEmpty }, id: \.self) {
                Text($0).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Foglio del servizio") {
    FoglioServizioView(data: PreviewServizioData(), preconto: PreviewPrecontoData())
}
#endif
