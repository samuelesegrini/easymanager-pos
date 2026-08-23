import Foundation
import Observation
import EMCore
import EMCoreDomain
import EMDesignSystem

/// La ricetta di un piatto, come stato che si può guidare.
///
/// Stava dentro la vista: caricare, salvare, eliminare e ricaricare erano
/// funzioni private di uno `struct View`, quindi l'unico modo di eseguirle era
/// disegnare la schermata. La seam sotto era già sostituibile — questa classe è
/// ciò che le dà qualcosa a cui essere sostituita **sopra**.
@Observable
@MainActor
final class RicettaModel {
    private(set) var righe: [RecipeItem] = []
    private(set) var prodotti: [ProductStock] = []
    private(set) var costi: [ProductCost] = []
    private(set) var costoPiatto: DishCost?
    private(set) var caricamento = false
    var avviso: EMNoticeState?

    private let data: any RecipeData
    private let menuItemID: UUID

    init(data: any RecipeData, menuItemID: UUID) {
        self.data = data
        self.menuItemID = menuItemID
    }

    /// I prodotti che la ricetta non usa ancora: quelli fra cui si sceglie.
    var prodottiDisponibili: [ProductStock] {
        let usati = Set(righe.map(\.productId))
        return prodotti.filter { !usati.contains($0.id) }
    }

    /// Il costo unitario di un prodotto, se il magazzino lo conosce.
    func costo(perProdotto id: UUID) -> ProductCost? {
        costi.first { $0.productId == id }
    }

    /// Il prodotto di una riga, se c'è ancora a magazzino.
    func prodotto(perRiga riga: RecipeItem) -> ProductStock? {
        prodotti.first { $0.id == riga.productId }
    }

    func carica() async {
        caricamento = true
        defer { caricamento = false }
        do {
            // Una lettura sola: righe, prodotti, costi e costo del piatto devono
            // raccontare la stessa ricetta, non quattro istanti diversi.
            let scheda = try await data.sheet(menuItemID: menuItemID)
            righe = scheda.items
            prodotti = scheda.products
            costi = scheda.costs
            costoPiatto = scheda.dishCost
            avviso = nil
        } catch {
            avviso = EMNoticeState(.errore, error.displayMessage)
        }
    }

    func salva(productID: UUID, quantity: Double) async {
        // Una quantità non positiva non è una riga: il trigger di scarico la
        // prenderebbe sul serio e toglierebbe zero, o aggiungerebbe.
        guard quantity > 0 else {
            avviso = EMNoticeState(.errore, String(localized: "La quantità dev'essere positiva."))
            return
        }
        do {
            try await data.saveItem(menuItemID: menuItemID, productID: productID, quantity: quantity)
            await carica()
        } catch {
            avviso = EMNoticeState(.errore, error.displayMessage)
        }
    }

    /// Elimina le righe indicate, e si ferma alla prima che non se ne va.
    ///
    /// Proseguire dopo un errore lascerebbe la ricetta a metà senza dirlo: si
    /// rilegge comunque, perché quelle già tolte sono tolte davvero.
    func elimina(_ indici: IndexSet) async {
        var caduta: AdminDataFailure?
        for indice in indici where indice < righe.count {
            do {
                try await data.deleteItem(id: righe[indice].id)
            } catch {
                caduta = error
                break
            }
        }
        await carica()
        if let caduta { avviso = EMNoticeState(.errore, caduta.displayMessage) }
    }
}
