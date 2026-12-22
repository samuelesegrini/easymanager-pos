import SwiftUI

/// Le stampanti che rispondono sulla rete, da toccare invece di copiare un IP.
struct RicercaDispositiviView: View {
    let scelto: (DispositivoTrovato) -> Void
    @State private var ricerca = RicercaDispositivi()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(ricerca.trovati) { dispositivo in
                    Button {
                        scelto(dispositivo)
                        dismiss()
                    } label: {
                        LabeledContent(dispositivo.nome, value: dispositivo.indirizzo)
                    }
                }
                if ricerca.trovati.isEmpty && !ricerca.bloccata {
                    HStack { ProgressView(); Text("Cerco sulla rete…") }
                }
            } footer: {
                if ricerca.bloccata {
                    Text("La rete locale non è raggiungibile. Controlla il Wi-Fi e, in Impostazioni ▸ Privacy ▸ Rete locale, che EasyManager sia acceso.")
                } else {
                    Text("Se un dispositivo non compare può non annunciarsi: l'indirizzo si legge nella sua stampa di stato e si scrive a mano.")
                }
            }
        }
        .navigationTitle("Cerca in rete")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
        .onAppear { ricerca.avvia() }
        .onDisappear { ricerca.ferma() }
    }
}
