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
    /// Le varianti dei piatti scelti dentro un menù: la cottura della tagliata.
    @State private var variantiDelleScelte: [ComboChoice: Set<MenuItem.Variant>] = [:]

    /// Il supplemento delle scelte fatte finora, varianti comprese: la riga di
    /// un piatto dentro un menù vale zero, e il suo scarto sta sul menù.
    private var supplemento: Int {
        scelte.reduce(0) { somma, scelta in
            somma + (opzioni.first {
                $0.groupId == scelta.groupId && $0.menuItemId == scelta.menuItemId
            }?.priceDeltaCents ?? 0)
                + (variantiDelleScelte[scelta] ?? []).reduce(0) { $0 + $1.priceDeltaCents }
        }
    }

    /// Le scelte come viaggiano verso il server, con le loro varianti.
    private var scelteConVarianti: [ComboChoice] {
        scelte.map { scelta in
            ComboChoice(
                groupId: scelta.groupId, menuItemId: scelta.menuItemId,
                variants: (variantiDelleScelte[scelta] ?? [])
                    .sorted { $0.name < $1.name }
                    .map { OrderVariant(name: $0.name, priceDeltaCents: $0.priceDeltaCents) })
        }
    }

    private var libere: [MenuItem.Variant] { item.variants.filter { $0.group == nil } }

    /// `true` quando ogni gruppo, di varianti e di scelte, ha il numero che
    /// pretende.
    ///
    /// Il server rifiuterebbe comunque, ma farlo scoprire dopo l'invio è un giro
    /// inutile in mezzo al servizio.
    private var composizioneCompleta: Bool {
        item.unsatisfiedVariantGroup(in: selectedVariants) == nil
            && gruppi.allSatisfy { gruppo in
                scelte.filter { $0.groupId == gruppo.id }.count >= gruppo.minChoices
            }
            && scelte.allSatisfy { scelta in
                piatto(scelta.menuItemId)?
                    .unsatisfiedVariantGroup(in: variantiDelleScelte[scelta] ?? []) == nil
            }
    }

    private func piatto(_ menuItemId: UUID) -> MenuItem? {
        piatti.first { $0.id == menuItemId }
    }

    private func nome(_ menuItemId: UUID) -> String {
        piatto(menuItemId)?.name ?? String(localized: "piatto rimosso", bundle: .module)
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
            variantiDelleScelte[scelta] = nil
            return
        }
        var delGruppo = scelte.filter { $0.groupId == gruppo.id }
        if delGruppo.count >= gruppo.maxChoices, let piuVecchia = delGruppo.first {
            scelte.removeAll { $0 == piuVecchia }
            variantiDelleScelte[piuVecchia] = nil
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
                ForEach(item.variantGroups) { gruppo in
                    VariantGroupSection(title: gruppo.name, item: item, group: gruppo,
                                        selection: $selectedVariants)
                }
                if !libere.isEmpty {
                    Section(String(localized: "Varianti", bundle: .module)) {
                        ForEach(libere, id: \.self) { variant in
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
                    ForEach(scelte.filter { $0.groupId == gruppo.id }, id: \.self) { scelta in
                        if let piatto = piatto(scelta.menuItemId) {
                            ForEach(piatto.variantGroups) { varianti in
                                VariantGroupSection(
                                    title: "\(piatto.name) · \(varianti.name)",
                                    item: piatto, group: varianti,
                                    selection: Binding(
                                        get: { variantiDelleScelte[scelta] ?? [] },
                                        set: { variantiDelleScelte[scelta] = $0 }))
                            }
                        }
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
                        onAdd(quantity, variants, note, course, scelteConVarianti, supplemento)
                        dismiss()
                    }
                    // Una tagliata senza cottura o un menù composto senza le
                    // scelte obbligatorie il server li rifiuta: meglio non farlo partire che farlo tornare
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

/// Un gruppo di varianti con la sua regola: si tocca una riga per scegliere.
private struct VariantGroupSection: View {
    let title: String
    let item: MenuItem
    let group: MenuItem.VariantGroup
    @Binding var selection: Set<MenuItem.Variant>

    var body: some View {
        Section {
            ForEach(item.variants.filter { $0.group == group.name }, id: \.self) { variant in
                let scelta = selection.contains(variant)
                Button {
                    selection = OrderTakingViewState.toggling(
                        variant, in: group, selection: selection)
                } label: {
                    HStack {
                        Text(variant.name)
                        Spacer()
                        if variant.priceDeltaCents != 0 {
                            Text(OrderTakingViewState.formattedVariantDelta(variant.priceDeltaCents))
                                .foregroundStyle(.secondary)
                        }
                        if scelta {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(scelta ? .isSelected : [])
            }
        } header: {
            Text(title)
        } footer: {
            Text(group.selectionRule)
        }
    }
}
