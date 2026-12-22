import SwiftUI

/// L'elenco dei modelli, per marca, come sono scritti sulla scatola.
struct SceltaModelloView: View {
    let genere: String
    let scelto: String?
    let scegli: (ModelloDispositivo) -> Void

    @State private var ricerca = ""
    @Environment(\.dismiss) private var dismiss

    /// Le marche nell'ordine dell'elenco, che tiene in fondo «Altra marca».
    nonisolated static func perMarca(_ genere: String, ricerca: String) -> [(marca: String, modelli: [ModelloDispositivo])] {
        let modelli = CatalogoModelli.modelli(genere).filter {
            ricerca.isEmpty || $0.titolo.localizedStandardContains(ricerca)
        }
        var marche: [String] = []
        for modello in modelli where !marche.contains(modello.marca) { marche.append(modello.marca) }
        return marche.map { marca in (marca, modelli.filter { $0.marca == marca }) }
    }

    var body: some View {
        let gruppi = Self.perMarca(genere, ricerca: ricerca)
        List {
            ForEach(gruppi, id: \.marca) { gruppo in
                Section(gruppo.marca) {
                    ForEach(gruppo.modelli) { modello in
                        Button {
                            scegli(modello)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(modello.nome)
                                    Text(modello.provato ? "Provato" : "Sperimentale")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if modello.id == scelto { Image(systemName: "checkmark") }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }
        }
        .overlay {
            if gruppi.isEmpty {
                ContentUnavailableView(
                    "Modello non in elenco", systemImage: "questionmark.square",
                    description: Text("Prova con «Altra marca»: molti apparecchi parlano lo stesso linguaggio."))
            }
        }
        .searchable(text: $ricerca, prompt: "Marca o modello")
        .navigationTitle("Modello")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
#Preview("Stampanti") {
    NavigationStack { SceltaModelloView(genere: "receipt_printer", scelto: "star-mcprint3") { _ in } }
}
#endif
