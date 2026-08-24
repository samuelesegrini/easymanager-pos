import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

/// Le categorie del menù, come stato che si può guidare.
@Observable
@MainActor
final class CategorieModel {
    private(set) var categorie: [MenuCategory] = []
    private(set) var piatti: [MenuItem] = []
    private(set) var caricamento = false
    var avviso: EMNoticeState?

    private let menu: any MenuAdminData

    init(menu: any MenuAdminData) {
        self.menu = menu
    }

    /// Quanti piatti stanno dentro una categoria.
    ///
    /// Serve prima di proporre la cancellazione: `menu_items.category_id` è
    /// `NOT NULL` senza cascata, quindi una categoria piena non se ne va.
    func quantiPiatti(in categoria: MenuCategory) -> Int {
        piatti.count { $0.categoryId == categoria.id }
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            // Una lettura sola: categorie e piatti devono raccontare lo stesso
            // menù, o il conteggio dei piatti dentro sarebbe di un altro istante.
            let catalog = try await menu.catalog()
            categorie = catalog.categories
            piatti = catalog.items
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }
}

/// La scheda di una categoria, come stato che si può guidare.
@Observable
@MainActor
final class CategoriaSchedaModel {
    var nome: String
    var ordine: Int
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    private let menu: any MenuAdminData
    private let categoria: MenuCategory?

    init(menu: any MenuAdminData, categoria: MenuCategory?) {
        self.menu = menu
        self.categoria = categoria
        self.nome = categoria?.name ?? ""
        self.ordine = categoria?.sort ?? 0
    }

    /// `false` per una categoria che non esiste ancora.
    var esistente: Bool { categoria != nil }

    var puoSalvare: Bool {
        !inCorso && !nome.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            _ = try await menu.saveCategory(MenuCategory(
                id: categoria?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces),
                sort: ordine
            ))
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }

    func elimina() async {
        guard let categoria else { return }
        inCorso = true
        defer { inCorso = false }
        do {
            try await menu.deleteCategory(id: categoria.id)
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }
}
