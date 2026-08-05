import Foundation

/// Un cliente con il suo saldo punti (vista `customer_points`).
///
/// Il saldo è la somma dei movimenti, non un contatore memorizzato: non può
/// disallinearsi dagli incassi e dai riscatti che l'hanno prodotto.
public struct CustomerPoints: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del cliente.
    public let id: UUID
    public let name: String
    /// Il codice della tessera (QR/barcode), se emessa.
    public let cardCode: String?
    /// Un contatto libero (telefono, email).
    public let contact: String?
    /// Il saldo punti disponibile.
    public let punti: Int

    public init(id: UUID, name: String, cardCode: String?, contact: String?, punti: Int) {
        self.id = id
        self.name = name
        self.cardCode = cardCode
        self.contact = contact
        self.punti = punti
    }

    enum CodingKeys: String, CodingKey {
        case name, contact, punti
        case id = "customer_id"
        case cardCode = "card_code"
    }
}

/// Quanto un cliente deve ancora, sui conti lasciati in sospeso
/// (vista `customer_open_balance`).
///
/// Chi non deve niente non compare: la vista non lo restituisce affatto, così
/// una sezione «Da saldare» vuota vuol dire davvero che non deve niente nessuno.
public struct CustomerOpenBalance: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    /// Il codice della tessera, se emessa.
    public let cardCode: String?
    /// Il totale addebitato sui conti ancora scoperti, in centesimi.
    public let chargedCents: Int
    /// Quanto è già stato versato su quei conti.
    public let paidCents: Int
    /// Quanto resta da saldare.
    public let balanceCents: Int
    /// Da quando è aperto il più vecchio conto scoperto.
    public let oldestAt: Date?
    /// Su quanti conti è distribuito il debito.
    public let ordersCount: Int

    public init(id: UUID, name: String, cardCode: String?, chargedCents: Int,
                paidCents: Int, balanceCents: Int, oldestAt: Date?, ordersCount: Int) {
        self.id = id
        self.name = name
        self.cardCode = cardCode
        self.chargedCents = chargedCents
        self.paidCents = paidCents
        self.balanceCents = balanceCents
        self.oldestAt = oldestAt
        self.ordersCount = ordersCount
    }

    enum CodingKeys: String, CodingKey {
        case name
        case id = "customer_id"
        case cardCode = "card_code"
        case chargedCents = "charged_cents"
        case paidCents = "paid_cents"
        case balanceCents = "balance_cents"
        case oldestAt = "oldest_at"
        case ordersCount = "orders_count"
    }
}

/// Le regole punti configurate (tabella `loyalty_settings`, riga unica).
public struct LoyaltySettings: Codable, Sendable, Equatable {
    /// Quanti centesimi di spesa valgono un punto (100 = 1 punto ogni euro).
    public let centsPerPoint: Int
    /// Quanto vale un punto in sconto, in centesimi.
    public let pointValueCents: Int

    public init(centsPerPoint: Int, pointValueCents: Int) {
        self.centsPerPoint = centsPerPoint
        self.pointValueCents = pointValueCents
    }

    enum CodingKeys: String, CodingKey {
        case centsPerPoint = "cents_per_point"
        case pointValueCents = "point_value_cents"
    }

    /// I valori di default dello schema, per quando la lettura non è ancora arrivata.
    public static let standard = LoyaltySettings(centsPerPoint: 100, pointValueCents: 5)
}

#if DEBUG
public extension CustomerPoints {
    static func preview(_ name: String, punti: Int, card: String? = "TESSERA-1") -> CustomerPoints {
        CustomerPoints(id: UUID(), name: name, cardCode: card,
                       contact: "\(name.lowercased())@example.com", punti: punti)
    }

    static let previewList: [CustomerPoints] = [
        .preview("Cliente Dev", punti: 120),
        .preview("Anna Verdi", punti: 8, card: "TESSERA-2"),
        .preview("Luca Neri", punti: 0, card: nil),
    ]
}
#endif
