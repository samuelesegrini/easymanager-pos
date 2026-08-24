import Foundation
import Observation
import EMCoreDomain

/// Il menù come lo si sfoglia in amministrazione.
@Observable
@MainActor
final class MenuListModel {
    private(set) var categorie: [MenuCategory] = []
    private(set) var piatti: [MenuItem] = []
    private(set) var caricamento = false
    var soloEsauriti = false

    private let menu: any MenuAdminData

    init(menu: any MenuAdminData) {
        self.menu = menu
    }

    /// I piatti di una categoria, filtrati dall'interruttore «solo esauriti».
    func piatti(di categoria: MenuCategory) -> [MenuItem] {
        piatti.filter {
            $0.categoryId == categoria.id && (!soloEsauriti || $0.isSoldOut)
        }
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        // Una lettura sola: categorie e piatti arrivano coerenti fra loro,
        // e una rete che cade non lascia mezzo menù a schermo.
        guard let catalog = try? await menu.catalog() else { return }
        categorie = catalog.categories
        piatti = catalog.items
    }

    /// Segna un piatto esaurito, o lo rimette in vendita.
    func inverti(esaurito piatto: MenuItem) async {
        try? await menu.setSoldOut(itemID: piatto.id, !piatto.isSoldOut)
        await carica()
    }
}

/// La ricerca nel menù, come stato che si può guidare.
///
/// Il modello on-device non gira in preview, ed è la ragione per cui questo
/// stato va potuto guidare da fuori: lo stato iniziale, quello che cerca, e
/// quello che non ha trovato niente sono tre schermate diverse.
@Observable
@MainActor
final class MenuSearchModel {
    var query = ""
    private(set) var risultati: [MenuItem] = []
    private(set) var inCorso = false
    /// `true` dopo la prima ricerca: prima non si dice «nessun risultato»,
    /// perché non si è ancora cercato niente.
    private(set) var haCercato = false

    private let menu: any MenuAdminData
    private var categorie: [MenuCategory]
    private var piatti: [MenuItem]

    init(
        menu: any MenuAdminData,
        categorie: [MenuCategory] = [],
        piatti: [MenuItem] = []
    ) {
        self.menu = menu
        self.categorie = categorie
        self.piatti = piatti
    }

    func caricaMenu() async {
        guard let catalog = try? await menu.catalog() else { return }
        categorie = catalog.categories
        piatti = catalog.items
    }

    func cerca() async {
        inCorso = true
        defer { inCorso = false; haCercato = true }
        risultati = await MenuSearch.search(query, in: piatti, categories: categorie)
    }
}
