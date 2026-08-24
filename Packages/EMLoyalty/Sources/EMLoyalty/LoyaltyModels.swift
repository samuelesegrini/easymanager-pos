public import Foundation

/// A coherent loyalty register snapshot.
public struct LoyaltyOverview: Sendable, Equatable {
    public let customers: [CustomerPoints]
    public let openBalances: [CustomerOpenBalance]
    public let settings: LoyaltySettings

    public init(
        customers: [CustomerPoints],
        openBalances: [CustomerOpenBalance],
        settings: LoyaltySettings
    ) {
        self.customers = customers
        self.openBalances = openBalances
        self.settings = settings
    }
}

/// Un cliente con il suo saldo punti (vista `customer_points`).
///
/// Il saldo è la somma dei movimenti, non un contatore memorizzato: non può
/// disallinearsi dagli incassi e dai riscatti che l'hanno prodotto.
public struct CustomerPoints: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del cliente.
    public let customerId: UUID
    public var id: UUID { customerId }
    public let name: String
    /// Il codice della tessera (QR/barcode), se emessa.
    public let cardCode: String?
    /// Un contatto libero (telefono, email).
    public let contact: String?
    /// Il saldo punti disponibile.
    public let punti: Int

    /// Costruisce un cliente da valori espliciti.
    ///
    /// Come ``Order`` e ``FiscalDocument``: un valore di dominio si costruisce.
    /// Senza, un doppio deterministico non può nemmeno scalare un saldo punti.
    public init(
        customerId: UUID,
        name: String,
        cardCode: String? = nil,
        contact: String? = nil,
        punti: Int
    ) {
        self.customerId = customerId
        self.name = name
        self.cardCode = cardCode
        self.contact = contact
        self.punti = punti
    }

}

/// Quanto un cliente deve ancora, sui conti lasciati in sospeso
/// (vista `customer_open_balance`).
///
/// Chi non deve niente non compare: la vista non lo restituisce affatto, così
/// una sezione «Da saldare» vuota vuol dire davvero che non deve niente nessuno.
public struct CustomerOpenBalance: Codable, Sendable, Identifiable, Equatable {
    /// L'identificativo del cliente.
    public let customerId: UUID
    public var id: UUID { customerId }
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

    public init(customerId: UUID, name: String, cardCode: String?, chargedCents: Int,
         paidCents: Int, balanceCents: Int, oldestAt: Date?, ordersCount: Int) {
        self.customerId = customerId
        self.name = name
        self.cardCode = cardCode
        self.chargedCents = chargedCents
        self.paidCents = paidCents
        self.balanceCents = balanceCents
        self.oldestAt = oldestAt
        self.ordersCount = ordersCount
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


    /// I valori di default dello schema, per quando la lettura non è ancora arrivata.
    public static let standard = LoyaltySettings(centsPerPoint: 100, pointValueCents: 5)
}

#if DEBUG
public extension CustomerPoints {
    static func preview(_ name: String, punti: Int, card: String? = "TESSERA-1") -> CustomerPoints {
        CustomerPoints(customerId: UUID(), name: name, cardCode: card,
                       contact: "\(name.lowercased())@example.com", punti: punti)
    }

    static let previewList: [CustomerPoints] = [
        .preview("Cliente Dev", punti: 120),
        .preview("Anna Verdi", punti: 8, card: "TESSERA-2"),
        .preview("Luca Neri", punti: 0, card: nil),
    ]
}
#endif
