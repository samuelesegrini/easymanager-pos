import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// La composizione di un piatto: i gruppi di scelta e le loro opzioni.
///
/// Si apre dalla scheda del piatto, perché è una proprietà di quel piatto e non
/// un'entità che vive per conto suo. Un piatto senza gruppi è un piatto normale:
/// questa schermata non lo trasforma finché non si aggiunge il primo gruppo.
///
/// La cardinalità è ciò che rende lo stesso meccanismo capace di fare sia il
/// menù di lavoro (una scelta obbligatoria per gruppo) sia il poke (da uno a
/// cinque ingredienti dallo stesso gruppo).
struct ComboEditorView: View {
    /// Perché un gruppo non è salvabile.
    enum Problema: Equatable { case nomeMancante, cardinalitaImpossibile }

    /// Controlla un gruppo prima del salvataggio.
    ///
    /// Stesse regole del vincolo `combo_groups_cardinalita` sul database: qui per
    /// dirlo subito, là perché è il database a doverle garantire. Se le due
    /// divergessero, l'editor accetterebbe qualcosa che il server rifiuta.
    nonisolated static func validate(_ group: ComboGroup) -> Problema? {
        if group.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if group.maxChoices < 1 || group.maxChoices < group.minChoices {
            return .cardinalitaImpossibile
        }
        return nil
    }

    let client: SupabaseClient
    let item: MenuItem
    let piatti: [MenuItem]

    @State private var gruppi: [ComboGroup] = []
    @State private var opzioni: [ComboOption] = []
    @State private var avviso: String?
    @State private var caricamento = false

    var body: some View {
        List {
            ForEach(gruppi) { gruppo in
                Section {
                    ForEach(opzioni.filter { $0.groupId == gruppo.id }) { opzione in
                        HStack {
                            Text(nome(opzione.menuItemId))
                            Spacer()
                            Text(opzione.priceDeltaCents == 0
                                 ? String(localized: "compreso")
                                 : "+ \(EMMoneyFormat.testo(cents: opzione.priceDeltaCents))")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .onDelete { indici in
                        let delGruppo = opzioni.filter { $0.groupId == gruppo.id }
                        Task { await elimina(opzioni: indici.map { delGruppo[$0].id }) }
                    }
                    Menu("Aggiungi opzione") {
                        // Un piatto non può essere opzione di se stesso: sarebbe
                        // un menù che contiene se stesso.
                        ForEach(piatti.filter { $0.id != item.id }) { piatto in
                            Button(piatto.name) { Task { await aggiungi(piatto, a: gruppo) } }
                        }
                    }
                    Stepper("Minimo \(gruppo.minChoices)",
                            value: binding(gruppo, minimo: true),
                            in: 0...max(1, gruppo.maxChoices))
                    Stepper("Massimo \(gruppo.maxChoices)",
                            value: binding(gruppo, minimo: false),
                            in: max(1, gruppo.minChoices)...10)
                } header: {
                    Text(gruppo.name)
                } footer: {
                    Text(gruppo.regola)
                }
            }
            .onDelete { indici in
                Task { await elimina(gruppi: indici.map { gruppi[$0].id }) }
            }

            Section {
                Button("Nuovo gruppo", systemImage: "plus") { Task { await nuovoGruppo() } }
            }
            if let avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .overlay {
            if gruppi.isEmpty && !caricamento {
                ContentUnavailableView(
                    "Piatto semplice", systemImage: "square.stack.3d.up.slash",
                    description: Text("Aggiungi un gruppo per farne un menù composto: un menù di lavoro, una piadina, un poke."))
            }
        }
        .navigationTitle(item.name)
        .task { await carica() }
    }

    private func nome(_ id: UUID) -> String {
        piatti.first { $0.id == id }?.name ?? String(localized: "piatto rimosso")
    }

    /// Un binding che salva a ogni scatto dello stepper.
    ///
    /// La schermata è di configurazione, non di servizio: aspettare un bottone
    /// «Salva» qui vorrebbe dire perdere le modifiche uscendo.
    private func binding(_ gruppo: ComboGroup, minimo: Bool) -> Binding<Int> {
        Binding(
            get: { minimo ? gruppo.minChoices : gruppo.maxChoices },
            set: { nuovo in
                let aggiornato = ComboGroup(
                    id: gruppo.id, menuItemId: gruppo.menuItemId, name: gruppo.name,
                    minChoices: minimo ? nuovo : gruppo.minChoices,
                    maxChoices: minimo ? gruppo.maxChoices : nuovo,
                    sort: gruppo.sort)
                Task { await salva(aggiornato) }
            })
    }

    private func carica() async {
        caricamento = true
        defer { caricamento = false }
        let menu = MenuRepository(client: client)
        gruppi = ((try? await menu.comboGroups()) ?? [])
            .filter { $0.menuItemId == item.id }
        let idGruppi = Set(gruppi.map(\.id))
        opzioni = ((try? await menu.comboOptions()) ?? [])
            .filter { idGruppi.contains($0.groupId) }
    }

    private func nuovoGruppo() async {
        await salva(ComboGroup(id: UUID(), menuItemId: item.id,
                               name: String(localized: "Nuovo gruppo"),
                               minChoices: 1, maxChoices: 1, sort: gruppi.count))
    }

    private func salva(_ gruppo: ComboGroup) async {
        if let problema = Self.validate(gruppo) {
            avviso = problema == .nomeMancante
                ? String(localized: "Il gruppo ha bisogno di un nome.")
                : String(localized: "Il massimo dev'essere almeno 1 e non meno del minimo.")
            return
        }
        do {
            _ = try await MenuRepository(client: client).saveComboGroup(gruppo)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: "Salvataggio rifiutato: i menù composti li configura solo la postazione admin.")
        }
    }

    private func aggiungi(_ piatto: MenuItem, a gruppo: ComboGroup) async {
        do {
            _ = try await MenuRepository(client: client).saveComboOption(
                ComboOption(id: UUID(), groupId: gruppo.id, menuItemId: piatto.id))
            avviso = nil
            await carica()
        } catch {
            // L'unique (group_id, menu_item_id) impedisce lo stesso piatto due
            // volte nello stesso gruppo: è un doppione, non un errore grave.
            avviso = String(localized: "\(piatto.name) è già un'opzione di questo gruppo.")
        }
    }

    private func elimina(opzioni ids: [UUID]) async {
        for id in ids { try? await MenuRepository(client: client).deleteComboOption(id: id) }
        await carica()
    }

    private func elimina(gruppi ids: [UUID]) async {
        for id in ids { try? await MenuRepository(client: client).deleteComboGroup(id: id) }
        await carica()
    }
}
