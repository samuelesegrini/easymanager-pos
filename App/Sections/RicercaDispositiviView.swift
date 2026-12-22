import SwiftUI

/// Le stampanti che rispondono in rete o in Bluetooth, da toccare invece di
/// copiare un indirizzo.
struct RicercaDispositiviView: View {
    var bluetooth = false
    let scelto: (DispositivoTrovato) -> Void
    @State private var ricerca = RicercaDispositivi()
    @State private var ricercaBluetooth = RicercaBluetooth()
    @Environment(\.dismiss) private var dismiss

    private var trovati: [DispositivoTrovato] { bluetooth ? ricercaBluetooth.trovati : ricerca.trovati }
    private var bloccata: Bool { bluetooth ? ricercaBluetooth.bloccata : ricerca.bloccata }

    var body: some View {
        List {
            Section {
                ForEach(trovati) { dispositivo in
                    Button {
                        scelto(dispositivo)
                        dismiss()
                    } label: {
                        if bluetooth {
                            Text(dispositivo.nome)
                        } else {
                            LabeledContent(dispositivo.nome, value: dispositivo.indirizzo)
                        }
                    }
                }
                if trovati.isEmpty && !bloccata {
                    HStack { ProgressView(); Text(bluetooth ? "Cerco in Bluetooth…" : "Cerco sulla rete…") }
                }
            } footer: {
                if bluetooth {
                    if bloccata {
                        Text("Il Bluetooth non è disponibile. Controlla che sia acceso e, in Impostazioni ▸ Privacy ▸ Bluetooth, che EasyManager sia attivo.")
                    } else {
                        Text("Compare tutto quello che ha un nome, non solo le stampanti. Se la tua manca, spegnila e riaccendila: potrebbe essere collegata a un altro apparecchio.")
                    }
                } else if bloccata {
                    Text("La rete locale non è raggiungibile. Controlla il Wi-Fi e, in Impostazioni ▸ Privacy ▸ Rete locale, che EasyManager sia acceso.")
                } else {
                    Text("Se un dispositivo non compare può non annunciarsi: l'indirizzo si legge nella sua stampa di stato e si scrive a mano.")
                }
            }
        }
        .navigationTitle(bluetooth ? "Cerca in Bluetooth" : "Cerca in rete")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
        }
        .onAppear { if bluetooth { ricercaBluetooth.avvia() } else { ricerca.avvia() } }
        .onDisappear { ricerca.ferma(); ricercaBluetooth.ferma() }
    }
}
