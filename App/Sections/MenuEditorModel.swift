import Foundation
import Observation
import EMCore
import EMCoreDomain

/// La scheda di un piatto, come stato che si può guidare.
///
/// La validazione era già una funzione pura fuori dalla vista; il salvataggio no.
/// Ed è lì che stanno le decisioni: non chiamare il server per una bozza che si
/// sa già rifiutata, non dire «prezzo non valido» quando è stato il server a dire
/// di no, e non chiudere la scheda quando il piatto non è stato scritto.
@Observable
@MainActor
final class MenuEditorModel {
    /// Perché un piatto non è salvabile.
    enum Problema: Equatable {
        case nomeMancante, prezzoNonValido, varianteSenzaNome, variantePortaSottoZero
        case gruppoSenzaScelte(String), variantiOmonime
    }

    var draft: MenuItemInput
    var avviso: String?
    private(set) var inCorso = false
    /// Alzato quando il piatto è stato scritto (o cancellato): la scheda si chiude.
    private(set) var chiusa = false

    private let menu: any MenuAdminData

    init(menu: any MenuAdminData, draft: MenuItemInput) {
        self.menu = menu
        self.draft = draft
    }

    /// Controlla un piatto prima del salvataggio.
    ///
    /// `nonisolated` per necessità, non per gusto: un membro statico che eredita
    /// l'isolamento fa cadere il controllo dinamico dell'esecutore appena una
    /// closure interna gira fuori dal thread principale — come nei test.
    /// - Parameter draft: La bozza in lavorazione.
    /// - Returns: Il ``Problema`` trovato, o `nil` se il piatto è valido.
    nonisolated static func validate(_ draft: MenuItemInput) -> Problema? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return .nomeMancante }
        if draft.priceCents < 0 { return .prezzoNonValido }
        if draft.variants.contains(where: {
            $0.name.trimmingCharacters(in: .whitespaces).isEmpty
        }) { return .varianteSenzaNome }
        if draft.variants.contains(where: { draft.priceCents + $0.priceDeltaCents < 0 }) {
            return .variantePortaSottoZero
        }
        for gruppo in draft.variantGroups
        where draft.variants.count(where: { $0.group == gruppo.name }) < max(1, gruppo.minChoices) {
            return .gruppoSenzaScelte(gruppo.name)
        }
        // La riga d'ordine porta il nome della variante e non il suo gruppo: due
        // omonime non si distinguerebbero, e il server le rifiuta.
        if !draft.variantGroups.isEmpty {
            let nomi = draft.variants.map { $0.name.trimmingCharacters(in: .whitespaces) }
            if Set(nomi).count < nomi.count { return .variantiOmonime }
        }
        return nil
    }

    // MARK: - Gruppi di varianti

    /// Aggiunge un gruppo «scegli una». Il nome lega le varianti al gruppo,
    /// quindi vuoto o ripetuto non entra.
    func aggiungiGruppo(_ nome: String) {
        guard let nome = nomeLibero(nome) else { return }
        draft.variantGroups.append(.init(name: nome))
    }

    /// Rinomina un gruppo e porta con sé le sue varianti.
    func rinominaGruppo(_ vecchio: String, in nome: String) {
        guard nome.trimmingCharacters(in: .whitespaces) != vecchio,
              let nome = nomeLibero(nome),
              let indice = draft.variantGroups.firstIndex(where: { $0.name == vecchio })
        else { return }
        draft.variantGroups[indice].name = nome
        spostaVarianti(da: vecchio, a: nome)
    }

    /// Toglie un gruppo; le sue varianti restano, libere.
    func eliminaGruppo(_ nome: String) {
        draft.variantGroups.removeAll { $0.name == nome }
        spostaVarianti(da: nome, a: nil)
    }

    private func nomeLibero(_ nome: String) -> String? {
        let nome = nome.trimmingCharacters(in: .whitespaces)
        guard !nome.isEmpty, !draft.variantGroups.contains(where: { $0.name == nome }) else {
            avviso = String(localized: "Un gruppo deve avere un nome, diverso dagli altri.")
            return nil
        }
        avviso = nil
        return nome
    }

    private func spostaVarianti(da vecchio: String, a nuovo: String?) {
        draft.variants = draft.variants.map {
            $0.group == vecchio
                ? .init(name: $0.name, priceDeltaCents: $0.priceDeltaCents, group: nuovo) : $0
        }
    }

    func salva() async {
        if let problema = Self.validate(draft) {
            avviso = Self.messaggio(problema)
            return
        }
        avviso = nil
        inCorso = true
        defer { inCorso = false }
        do {
            _ = try await menu.save(draft)
            chiusa = true
        } catch {
            // Non si dice «prezzo non valido» quando è il server ad aver detto
            // di no: quasi sempre la postazione non è admin.
            avviso = String(localized: """
                Salvataggio non riuscito: solo la postazione admin può modificare il menù.
                """)
        }
    }

    func elimina() async {
        guard let id = draft.id else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await menu.deleteItem(id: id)
            chiusa = true
        } catch {
            avviso = String(localized: """
                Il piatto compare in ordini già battuti: segnalo esaurito.
                """)
        }
    }

    private nonisolated static func messaggio(_ problema: Problema) -> String {
        switch problema {
        case .nomeMancante: String(localized: "Il piatto deve avere un nome.")
        case .prezzoNonValido: String(localized: "Prezzo non valido.")
        case .varianteSenzaNome: String(localized: "Ogni variante deve avere un nome.")
        case .variantePortaSottoZero:
            String(localized: "Una variante porta il prezzo sotto zero.")
        case .gruppoSenzaScelte(let nome):
            String(localized: "Il gruppo «\(nome)» non ha abbastanza varianti fra cui scegliere.")
        case .variantiOmonime:
            String(localized: "Due varianti hanno lo stesso nome.")
        }
    }
}
