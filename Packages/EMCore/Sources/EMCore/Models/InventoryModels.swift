import Foundation

/// Il tipo di movimento di magazzino.
public enum MovementKind: String, Codable, Sendable, CaseIterable {
    /// Merce che entra.
    case carico
    /// Merce che esce (consumo, spreco).
    case scarico
    /// Correzione di inventario.
    case rettifica
}

/// La giacenza di un prodotto: anagrafica più la somma dei movimenti (vista `product_stock`).
///
/// La giacenza è una query, non un contatore memorizzato: non può disallinearsi
/// dai movimenti che la compongono.
public struct ProductStock: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del prodotto.
    public let productId: UUID
    public var id: UUID { productId }
    /// Il nome del prodotto.
    public let name: String
    /// Il codice a barre, se censito.
    public let barcode: String?
    /// L'unità di misura (pz, kg, l…).
    public let unit: String
    /// La soglia sotto cui il prodotto finisce in lista della spesa.
    public let minStock: Double
    /// La giacenza attuale: somma di tutti i movimenti.
    public let giacenza: Double

    /// Crea una giacenza di prodotto.
    ///
    /// Resta pubblico: lo usa la preview di `MagazzinoView`, in EMInventoryManager.
    public init(productId: UUID, name: String, barcode: String?, unit: String,
                minStock: Double, giacenza: Double) {
        self.productId = productId
        self.name = name
        self.barcode = barcode
        self.unit = unit
        self.minStock = minStock
        self.giacenza = giacenza
    }

}

/// Un lotto con scadenza (vista `expiring_lots`), per l'alert scadenze.
public struct ExpiringLot: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il prodotto a cui il lotto appartiene.
    public let productId: UUID
    /// Il nome del prodotto.
    public let name: String
    /// La quantità caricata con questo lotto.
    public let quantity: Double
    /// Il codice di lotto, se indicato.
    public let lot: String?
    /// La data di scadenza.
    ///
    /// È un `date` di Postgres (`"2026-08-26"`): si legge e si scrive a
    /// mezzanotte UTC, lo stesso fuso in entrambi i versi, così la scadenza non
    /// slitta di un giorno.
    @PostgresDay<UTCDay> public private(set) var expiry: Date

    init(id: UUID, productId: UUID, name: String, quantity: Double,
         lot: String?, expiry: Date) {
        self.id = id
        self.productId = productId
        self.name = name
        self.quantity = quantity
        self.lot = lot
        self.expiry = expiry
    }

}

/// Una voce della lista della spesa (vista `shopping_list`): sotto soglia.
public struct ShoppingItem: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del prodotto.
    public let productId: UUID
    public var id: UUID { productId }
    public let name: String
    public let unit: String
    /// La soglia minima desiderata.
    public let minStock: Double
    /// Quanto ce n'è adesso.
    public let giacenza: Double

    init(productId: UUID, name: String, unit: String, minStock: Double, giacenza: Double) {
        self.productId = productId
        self.name = name
        self.unit = unit
        self.minStock = minStock
        self.giacenza = giacenza
    }

    /// Quanto manca per tornare a soglia.
    public var manca: Double { max(0, minStock - giacenza) }

}
