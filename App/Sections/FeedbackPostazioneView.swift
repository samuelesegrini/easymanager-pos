import SwiftUI
import EMCore
import EMDesignSystem

/// Come questa postazione vuole essere avvisata.
///
/// Ogni postazione regola i propri: il KDS della cucina può suonare mentre
/// l'iPhone di sala tace. Senza questa schermata l'unico modo di zittire l'app
/// sarebbe il volume di sistema dell'iPad — che spegne anche tutto il resto.
struct FeedbackPostazioneView: View {
    let model: AppModel
    let station: Station

    @State private var suono: Bool
    @State private var aptica: Bool
    @State private var volume: Double
    @State private var avviso: EMNoticeState?
    @State private var prova = 0

    init(model: AppModel, station: Station) {
        self.model = model
        self.station = station
        _suono = State(initialValue: station.soundEnabled)
        _aptica = State(initialValue: station.hapticsEnabled)
        _volume = State(initialValue: Double(station.soundVolume))
    }

    var body: some View {
        Form {
            Section("Postazione \(station.name)") {
                Toggle("Suono", isOn: $suono)
                if suono {
                    VStack(alignment: .leading) {
                        Text("Volume \(Int(volume))%")
                        Slider(value: $volume, in: 0...100, step: 5)
                            .accessibilityLabel("Volume degli avvisi")
                            .accessibilityValue("\(Int(volume)) per cento")
                    }
                }
                Toggle("Vibrazione", isOn: $aptica)
            }

            Section {
                Button("Prova") { prova += 1 }
                    .emTapTarget(.riga, allargaInLarghezza: true)
            } footer: {
                // L'iPad non ha il Taptic Engine: dirlo qui evita di far cercare
                // un guasto dove non c'e'.
                Text("Su iPad la vibrazione non è disponibile: l'avviso arriva come suono e come lampeggio.")
            }

            Section {
                EMButton("Salva") {
                    Task { await salva() }
                }
            }
        }
        .emNotice($avviso)
        // La prova usa le impostazioni **appena scelte**, non quelle salvate:
        // altrimenti si proverebbe sempre lo stato precedente.
        .environment(\.emFeedbackSettings,
                     EMFeedbackSettings(soundEnabled: suono, hapticsEnabled: aptica,
                                        volume: Int(volume)))
        .emFeedback(.richiamo, trigger: prova)
        .navigationTitle("Suono e vibrazione")
    }

    private func salva() async {
        do {
            try await model.stationRepository.updateFeedback(
                soundEnabled: suono, hapticsEnabled: aptica, volume: Int(volume))
            avviso = EMNoticeState(.conferma, String(localized: "Impostazioni salvate"))
            await model.reloadStation()
        } catch {
            avviso = EMNoticeState(.errore, error.localizedDescription)
        }
    }
}
