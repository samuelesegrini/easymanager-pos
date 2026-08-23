import Foundation
import Observation
import EMCoreDomain

/// La composizione di un piatto, come stato che si può guidare.
///
/// La validazione era già pura e fuori dalla vista; il resto no. Ed è nel resto
/// che stanno le decisioni: un gruppo che non arriva al server perché la
/// cardinalità è impossibile, un'opzione doppia che è un doppione e non un
/// guasto, una cancellazione che rilegge comunque.
@Observable
@MainActor
final class ComboEditorModel {
    /// Perché un gruppo non è salvabile.
    enum Problema: Equatable { case nomeMancante, cardinalitaImpossibile }

    private(set) var gruppi: [ComboGroup] = []
    private(set) var opzioni: [ComboOption] = []
    private(set) var caricamento = false
    var avviso: String?

    private let menu: any MenuAdminData
    private let item: MenuItem

    init(menu: any MenuAdminData, item: MenuItem) {
        self.menu = menu
        self.item = item
    }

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

    /// Le opzioni di un gruppo.
    func opzioni(di gruppo: ComboGroup) -> [ComboOption] {
        opzioni.filter { $0.groupId == gruppo.id }
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        let catalog = (try? await menu.catalog()) ?? MenuAdminCatalog()
        gruppi = catalog.comboGroups.filter { $0.menuItemId == item.id }
        let idGruppi = Set(gruppi.map(\.id))
        opzioni = catalog.comboOptions.filter { idGruppi.contains($0.groupId) }
    }

    func nuovoGruppo() async {
        await salva(ComboGroup(
            id: UUID(), menuItemId: item.id,
            name: String(localized: "Nuovo gruppo"),
            minChoices: 1, maxChoices: 1, sort: gruppi.count
        ))
    }

    func salva(_ gruppo: ComboGroup) async {
        if let problema = Self.validate(gruppo) {
            avviso = Self.messaggio(problema)
            return
        }
        do {
            _ = try await menu.saveComboGroup(gruppo)
            avviso = nil
            await carica()
        } catch {
            avviso = String(localized: """
                Salvataggio rifiutato: i menù composti li configura solo la postazione admin.
                """)
        }
    }

    func aggiungi(_ piatto: MenuItem, a gruppo: ComboGroup) async {
        do {
            _ = try await menu.saveComboOption(
                ComboOption(id: UUID(), groupId: gruppo.id, menuItemId: piatto.id)
            )
            avviso = nil
            await carica()
        } catch {
            // L'unique (group_id, menu_item_id) impedisce lo stesso piatto due
            // volte nello stesso gruppo: è un doppione, non un errore grave.
            avviso = String(localized: "\(piatto.name) è già un'opzione di questo gruppo.")
        }
    }

    func elimina(opzioni ids: [UUID]) async {
        for id in ids { try? await menu.deleteComboOption(id: id) }
        await carica()
    }

    func elimina(gruppi ids: [UUID]) async {
        for id in ids { try? await menu.deleteComboGroup(id: id) }
        await carica()
    }

    private nonisolated static func messaggio(_ problema: Problema) -> String {
        switch problema {
        case .nomeMancante:
            String(localized: "Il gruppo ha bisogno di un nome.")
        case .cardinalitaImpossibile:
            String(localized: "Il massimo dev'essere almeno 1 e non meno del minimo.")
        }
    }
}
