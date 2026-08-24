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
        return nil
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
        }
    }
}
