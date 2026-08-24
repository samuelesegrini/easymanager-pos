public import EMOrderTaking
import SwiftUI
import EMDesignSystem

struct DishConfigurationView: View {
    let item: MenuItem
    let isSending: Bool
    /// I gruppi di scelta di questo piatto, se è un menù composto.
    let gruppi: [ComboGroup]
    /// Le opzioni dei gruppi, e i piatti a cui puntano per nome e prezzo.
    let opzioni: [ComboOption]
    let piatti: [MenuItem]
    let onAdd: (Int, [MenuItem.Variant], String?, Int, [ComboChoice], Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var quantity = 1
    @State private var selectedVariants: Set<MenuItem.Variant> = []
    @State private var note = ""
    @State private var course = 1
    @State private var scelte: [ComboChoice] = []

    /// Il supplemento delle scelte fatte finora.
    private var supplemento: Int {
        scelte.reduce(0) { somma, scelta in
            somma + (opzioni.first {
                $0.groupId == scelta.groupId && $0.menuItemId == scelta.menuItemId
            }?.priceDeltaCents ?? 0)
        }
    }

    /// `true` quando ogni gruppo ha almeno il minimo di scelte che pretende.
    ///
    /// Il server rifiuterebbe comunque, ma farlo scoprire dopo l'invio è un giro
    /// inutile in mezzo al servizio.
    private var composizioneCompleta: Bool {
        gruppi.allSatisfy { gruppo in
            scelte.filter { $0.groupId == gruppo.id }.count >= gruppo.minChoices
        }
    }

    private func nome(_ menuItemId: UUID) -> String {
        piatti.first { $0.id == menuItemId }?.name ?? String(localized: "piatto rimosso", bundle: .module)
    }

    /// Aggiunge o toglie una scelta rispettando la cardinalità del gruppo.
    ///
    /// Raggiunto il massimo, la scelta nuova sostituisce la più vecchia di quel
    /// gruppo: è quello che ci si aspetta da un menù a scelta singola, dove
    /// toccare un'altra opzione vuol dire cambiare idea, non sbagliare.
    private func tocca(_ opzione: ComboOption, in gruppo: ComboGroup) {
        let scelta = ComboChoice(groupId: gruppo.id, menuItemId: opzione.menuItemId)
        if let indice = scelte.firstIndex(of: scelta) {
            scelte.remove(at: indice)
            return
        }
        var delGruppo = scelte.filter { $0.groupId == gruppo.id }
        if delGruppo.count >= gruppo.maxChoices, let piuVecchia = delGruppo.first {
            scelte.removeAll { $0 == piuVecchia }
            delGruppo.removeFirst()
        }
        scelte.append(scelta)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Quantità", bundle: .module)) {
                    Stepper("\(quantity)", value: $quantity, in: 1...99)
                }
                if !item.variants.isEmpty {
                    Section(String(localized: "Varianti", bundle: .module)) {
                        ForEach(item.variants, id: \.self) { variant in
                            Toggle(isOn: Binding(
                                get: { selectedVariants.contains(variant) },
                                set: { selected in
                                    selectedVariants = OrderTakingViewState.setting(
                                        variant, selected: selected, in: selectedVariants
                                    )
                                }
                            )) {
                                HStack {
                                    Text(variant.name)
                                    Spacer()
                                    Text(OrderTakingViewState.formattedVariantDelta(
                                        variant.priceDeltaCents
                                    ))
                                    .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                ForEach(gruppi) { gruppo in
                    Section {
                        ForEach(opzioni.filter { $0.groupId == gruppo.id }) { opzione in
                            Button {
                                tocca(opzione, in: gruppo)
                            } label: {
                                HStack {
                                    Text(nome(opzione.menuItemId))
                                    Spacer()
                                    if opzione.priceDeltaCents != 0 {
                                        Text(OrderTakingViewState.formattedVariantDelta(
                                            opzione.priceDeltaCents))
                                            .foregroundStyle(.secondary)
                                    }
                                    if scelte.contains(ComboChoice(groupId: gruppo.id,
                                                                   menuItemId: opzione.menuItemId)) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        Text(gruppo.name)
                    } footer: {
                        Text(gruppo.selectionRule)
                    }
                }
                Section(String(localized: "Portata", bundle: .module)) {
                    Picker(String(localized: "Portata", bundle: .module), selection: $course) {
                        Text("1ª", bundle: .module).tag(1)
                        Text("2ª", bundle: .module).tag(2)
                        Text("Dessert", bundle: .module).tag(3)
                    }
                    .pickerStyle(.segmented)
                }
                Section(String(localized: "Nota", bundle: .module)) {
                    TextField("Es. ben cotta", text: $note, axis: .vertical)
                }
            }
            .disabled(!OrderTakingViewState.allowsDraftInteraction(isSending: isSending))
            .navigationTitle(item.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Annulla", bundle: .module)) { dismiss() }
                        .disabled(!OrderTakingViewState.allowsDraftInteraction(
                            isSending: isSending
                        ))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Aggiungi", bundle: .module)) {
                        let variants = item.variants.filter {
                            selectedVariants.contains($0)
                        }
                        onAdd(quantity, variants, note, course, scelte, supplemento)
                        dismiss()
                    }
                    // Un menù composto senza le scelte obbligatorie il server lo
                    // rifiuta: meglio non farlo partire che farlo tornare
                    // indietro in mezzo al servizio.
                    .disabled(!OrderTakingViewState.allowsDraftInteraction(
                        isSending: isSending
                    ) || !composizioneCompleta)
                }
            }
        }
        .interactiveDismissDisabled(isSending)
        .presentationDetents([.medium, .large])
    }
}
