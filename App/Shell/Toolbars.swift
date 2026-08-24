import SwiftUI
import EMCore
import EMCoreDomain

// Blocchi di toolbar riusabili: invece di ricostruire gli stessi item vista per
// vista, ogni sezione compone questi. Un solo posto dove cambiano posizione,
// icona e comportamento — così la toolbar resta coerente in tutta l'app.

/// Il menu operatore, in coda alla toolbar di ogni sezione: chi è al turno, su
/// quale postazione, e il blocco. È l'identità della postazione, sempre a destra.
struct OperatorMenu: ToolbarContent {
    let model: AppModel
    let station: Station
    let staff: Staff
    /// Alzato dalla voce «Suono e vibrazione»; il foglio lo presenta lo shell,
    /// perché un `ToolbarContent` non può presentarne da sé.
    @Binding var feedbackAperto: Bool

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Section(staff.name) {
                    Label("Postazione \(station.name)", systemImage: "ipad")
                }
                Button("Suono e vibrazione", systemImage: "speaker.wave.2") {
                    feedbackAperto = true
                }
                Button("Blocca turno", systemImage: "lock") { model.lock() }
            } label: {
                Label(staff.name, systemImage: "person.crop.circle")
            }
        }
    }
}

/// Il pulsante «Aggiorna» delle sezioni che leggono dati: stessa posizione (in
/// testa) e stesso disabilita-mentre-carica ovunque, così ricaricare è un gesto
/// solo in tutta l'app.
struct RefreshButton: ToolbarContent {
    let isLoading: Bool
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Aggiorna", systemImage: "arrow.clockwise", action: action)
                .disabled(isLoading)
        }
    }
}
