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
    public let id: UUID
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

    public init(id: UUID, name: String, barcode: String?, unit: String,
                minStock: Double, giacenza: Double) {
        self.id = id
        self.name = name
        self.barcode = barcode
        self.unit = unit
        self.minStock = minStock
        self.giacenza = giacenza
    }

    enum CodingKeys: String, CodingKey {
        case name, barcode, unit, giacenza
        case id = "product_id"
        case minStock = "min_stock"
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
    public let expiry: Date

    public init(id: UUID, productId: UUID, name: String, quantity: Double,
                lot: String?, expiry: Date) {
        self.id = id
        self.productId = productId
        self.name = name
        self.quantity = quantity
        self.lot = lot
        self.expiry = expiry
    }

    enum CodingKeys: String, CodingKey {
        case id, name, quantity, lot, expiry
        case productId = "product_id"
    }

    /// `expiry` è un `date` di Postgres: arriva come `"2026-08-15"`, non come
    /// timestamp ISO completo, quindi il decoder standard lo rifiuterebbe.
    /// Si interpreta a mezzanotte UTC, lo stesso fuso con cui lo si scrive.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        productId = try c.decode(UUID.self, forKey: .productId)
        name = try c.decode(String.self, forKey: .name)
        quantity = try c.decode(Double.self, forKey: .quantity)
        lot = try c.decodeIfPresent(String.self, forKey: .lot)
        let raw = try c.decode(String.self, forKey: .expiry)
        guard let date = ExpiringLot.dayFormatter.date(from: raw) else {
            throw DecodingError.dataCorruptedError(
                forKey: .expiry, in: c, debugDescription: "data di scadenza non valida: \(raw)")
        }
        expiry = date
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .iso8601)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// Una voce della lista della spesa (vista `shopping_list`): sotto soglia.
public struct ShoppingItem: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del prodotto.
    public let id: UUID
    public let name: String
    public let unit: String
    /// La soglia minima desiderata.
    public let minStock: Double
    /// Quanto ce n'è adesso.
    public let giacenza: Double

    public init(id: UUID, name: String, unit: String, minStock: Double, giacenza: Double) {
        self.id = id
        self.name = name
        self.unit = unit
        self.minStock = minStock
        self.giacenza = giacenza
    }

    /// Quanto manca per tornare a soglia.
    public var manca: Double { max(0, minStock - giacenza) }

    enum CodingKeys: String, CodingKey {
        case name, unit, giacenza
        case id = "product_id"
        case minStock = "min_stock"
    }
}
