import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
@testable import EasyManager

/// Una ricetta che tiene tutto in memoria e registra cosa le è stato chiesto.
private final class RicettaDoppio: RecipeData, @unchecked Sendable {
    var scheda: RecipeSheet
    var failure: AdminDataFailure?
    var failOnDelete: AdminDataFailure?
    private(set) var salvate: [(UUID, Double)] = []
    private(set) var eliminate: [UUID] = []

    init(scheda: RecipeSheet) { self.scheda = scheda }

    func sheet(menuItemID: UUID) async throws(AdminDataFailure) -> RecipeSheet {
        if let failure { throw failure }
        return scheda
    }

    func saveItem(
        menuItemID: UUID, productID: UUID, quantity: Double
    ) async throws(AdminDataFailure) {
        if let failure { throw failure }
        salvate.append((productID, quantity))
    }

    func deleteItem(id: UUID) async throws(AdminDataFailure) {
        if let failOnDelete { throw failOnDelete }
        eliminate.append(id)
    }
}

private func riga(_ product: UUID, id: UUID = UUID()) -> RecipeItem {
    RecipeItem(id: id, menuItemId: UUID(), productId: product, quantity: 1)
}

/// Il flusso di una schermata di amministrazione, guidato senza disegnarla.
/// Prima viveva in funzioni private di uno `struct View`: l'unico modo di
/// eseguirlo era renderizzare la vista.
@MainActor
@Suite("Ricetta")
struct RicettaModelTests {
    private func doppio(righe: [RecipeItem] = [], prodotti: [ProductStock] = []) -> RicettaDoppio {
        RicettaDoppio(scheda: RecipeSheet(
            items: righe, products: prodotti, costs: [], dishCost: nil
        ))
    }

    @Test("Il caricamento riempie la scheda da una lettura sola")
    func loadFillsTheSheet() async {
        let prodotto = UUID()
        let store = doppio(righe: [riga(prodotto)])
        let model = RicettaModel(data: store, menuItemID: UUID())

        await model.carica()

        #expect(model.righe.count == 1)
        #expect(model.avviso == nil)
        #expect(!model.caricamento, "il caricamento si spegne anche quando riesce")
    }

    @Test("Un errore di lettura si dice, e non lascia la schermata in caricamento")
    func aReadFailureIsReportedAndClearsTheSpinner() async {
        let store = doppio()
        store.failure = .unauthenticated
        let model = RicettaModel(data: store, menuItemID: UUID())

        await model.carica()

        #expect(model.avviso != nil)
        #expect(!model.caricamento)
    }

    /// Il trigger di scarico prende sul serio quello che trova: una riga a zero
    /// toglierebbe zero, una negativa aggiungerebbe merce al magazzino.
    @Test("Una quantità non positiva non si salva")
    func aNonPositiveQuantityIsRefused() async {
        let store = doppio()
        let model = RicettaModel(data: store, menuItemID: UUID())

        await model.salva(productID: UUID(), quantity: 0)
        await model.salva(productID: UUID(), quantity: -2)

        #expect(store.salvate.isEmpty)
        #expect(model.avviso != nil)
    }

    @Test("Salvare rilegge, così a schermo c'è quello che è stato scritto")
    func savingRereads() async {
        let store = doppio()
        let model = RicettaModel(data: store, menuItemID: UUID())
        let prodotto = UUID()

        await model.salva(productID: prodotto, quantity: 2)

        #expect(store.salvate.count == 1)
        #expect(store.salvate.first?.1 == 2)
    }

    /// Proseguire dopo un errore lascerebbe la ricetta a metà senza dirlo.
    @Test("Un'eliminazione caduta si ferma e lo dice")
    func aFailedDeleteStopsAndSaysSo() async {
        let store = doppio(righe: [riga(UUID()), riga(UUID())])
        let model = RicettaModel(data: store, menuItemID: UUID())
        await model.carica()
        store.failOnDelete = .unavailable("rete")

        await model.elimina(IndexSet(integersIn: 0 ..< 2))

        #expect(store.eliminate.isEmpty)
        #expect(model.avviso != nil)
    }

    @Test("I prodotti già in ricetta non si ripropongono")
    func productsAlreadyInTheRecipeAreNotOffered() async {
        let usato = UUID()
        let libero = UUID()
        let store = doppio(
            righe: [riga(usato)],
            prodotti: [
                ProductStock(productId: usato, name: "Farina", barcode: nil,
                             unit: "kg", minStock: 0, giacenza: 10),
                ProductStock(productId: libero, name: "Zucchero", barcode: nil,
                             unit: "kg", minStock: 0, giacenza: 5),
            ]
        )
        let model = RicettaModel(data: store, menuItemID: UUID())
        await model.carica()

        #expect(model.prodottiDisponibili.map(\ProductStock.id) == [libero])
    }
}
