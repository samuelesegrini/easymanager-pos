public import Foundation

/// A coherent inventory read used by the engine and its adapters.
public struct InventoryOverview: Sendable, Equatable {
    public let stock: [ProductStock]
    public let shoppingList: [ShoppingItem]
    public let expiringLots: [ExpiringLot]
    public let productCosts: [ProductCost]
    public let dishCosts: [DishCost]

    public var shopping: [ShoppingItem] { shoppingList }
    public var expiring: [ExpiringLot] { expiringLots }
    public var costs: [ProductCost] { productCosts }

    public init(
        stock: [ProductStock],
        shoppingList: [ShoppingItem],
        expiringLots: [ExpiringLot],
        productCosts: [ProductCost],
        dishCosts: [DishCost]
    ) {
        self.stock = stock
        self.shoppingList = shoppingList
        self.expiringLots = expiringLots
        self.productCosts = productCosts
        self.dishCosts = dishCosts
    }

    public init(
        stock: [ProductStock],
        expiring: [ExpiringLot],
        shopping: [ShoppingItem],
        costs: [ProductCost],
        dishCosts: [DishCost] = []
    ) {
        self.init(
            stock: stock,
            shoppingList: shopping,
            expiringLots: expiring,
            productCosts: costs,
            dishCosts: dishCosts
        )
    }
}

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
    /// Resta pubblico: lo usa la preview di `MagazzinoView`, in EMInventory.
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
    public private(set) var expiry: Date

    public init(id: UUID, productId: UUID, name: String, quantity: Double,
         lot: String?, expiry: Date) {
        self.id = id
        self.productId = productId
        self.name = name
        self.quantity = quantity
        self.lot = lot
        self.expiry = expiry
    }

    private enum CodingKeys: String, CodingKey {
        case id, productId, name, quantity, lot, expiry
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        productId = try container.decode(UUID.self, forKey: .productId)
        name = try container.decode(String.self, forKey: .name)
        quantity = try container.decode(Double.self, forKey: .quantity)
        lot = try container.decodeIfPresent(String.self, forKey: .lot)
        expiry = try InventoryDay.date(
            container.decode(String.self, forKey: .expiry)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(productId, forKey: .productId)
        try container.encode(name, forKey: .name)
        try container.encode(quantity, forKey: .quantity)
        try container.encodeIfPresent(lot, forKey: .lot)
        try container.encode(InventoryDay.string(expiry), forKey: .expiry)
    }

}

private enum InventoryDay {
    static func date(_ value: String) throws -> Date {
        guard let date = formatter.date(from: value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: [], debugDescription: "Invalid inventory day: \(value)")
            )
        }
        return date
    }

    static func string(_ date: Date) -> String { formatter.string(from: date) }

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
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

    public init(productId: UUID, name: String, unit: String, minStock: Double, giacenza: Double) {
        self.productId = productId
        self.name = name
        self.unit = unit
        self.minStock = minStock
        self.giacenza = giacenza
    }

    /// Quanto manca per tornare a soglia.
    public var manca: Double { max(0, minStock - giacenza) }

}

/// Il costo corrente e il valore di un prodotto (vista `product_cost`).
///
/// Il costo è la media ponderata dei lotti **che ci sono ancora**, non di
/// quelli comprati in una finestra arbitraria di giorni: se il lotto pagato un
/// euro è finito e resta quello pagato due, il magazzino vale due.
public struct ProductCost: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del prodotto.
    public let productId: UUID
    public var id: UUID { productId }
    /// Il nome del prodotto.
    public let name: String
    /// Quanto ce n'è, sommando i residui dei lotti.
    public let giacenza: Double
    /// Quanto vale la giacenza, in centesimi; `nil` se nessun lotto ha un prezzo.
    public let valoreCents: Int?
    /// Il costo di una unità, in centesimi.
    ///
    /// `nil` vuol dire **non lo so**, ed è un'informazione: uno zero sarebbe una
    /// bugia, e si propagherebbe fino al food cost.
    public let costoUnitarioCents: Int?
}

/// Il costo di un piatto e quanto se ne sa (vista `dish_cost`).
///
/// Porta anche quanti ingredienti hanno un prezzo, perché una percentuale
/// calcolata su dati parziali è peggio di nessuna percentuale: sui food cost si
/// prendono decisioni.
public struct DishCost: Codable, Sendable, Identifiable, Equatable {
    /// Il piatto.
    public let menuItemId: UUID
    public var id: UUID { menuItemId }
    /// Il nome del piatto.
    public let name: String
    /// Il prezzo di vendita, in centesimi.
    public let priceCents: Int
    /// Quanti ingredienti ha la ricetta.
    public let ingredienti: Int
    /// Di quanti si conosce il costo.
    public let ingredientiConPrezzo: Int
    /// Il costo degli ingredienti di cui si sa il prezzo, in centesimi.
    public let costoCents: Int?

    /// `true` se il costo è calcolato su **tutti** gli ingredienti.
    ///
    /// Finché è `false` il numero è un minimo, non il food cost: la schermata
    /// deve dirlo, non arrotondarlo via.
    public var completo: Bool { ingredienti > 0 && ingredienti == ingredientiConPrezzo }

    /// Il food cost in percentuale sul prezzo di vendita; `nil` se non si sa
    /// tutto, o se il piatto è gratis.
    public var incidenzaPercentuale: Double? {
        guard completo, let costoCents, priceCents > 0 else { return nil }
        return Double(costoCents) / Double(priceCents) * 100
    }
}

/// Una riga di ricetta: quanto di un prodotto serve per una unità di piatto.
public struct RecipeItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il piatto.
    public let menuItemId: UUID
    /// L'ingrediente.
    public let productId: UUID
    /// Quanto ne serve per **una** unità del piatto.
    public let quantity: Double

    public init(id: UUID, menuItemId: UUID, productId: UUID, quantity: Double) {
        self.id = id
        self.menuItemId = menuItemId
        self.productId = productId
        self.quantity = quantity
    }
}
