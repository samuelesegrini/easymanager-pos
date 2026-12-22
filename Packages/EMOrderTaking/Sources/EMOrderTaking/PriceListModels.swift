public import Foundation

/// Errori di costruzione dei valori ricorrenti usati dai listini.
public enum PriceListValueError: Error, Sendable, Equatable {
    case invalidTime
}

/// Un'ora civile ricorrente, indipendente da data, fuso e formato di storage.
public struct ServiceTime: Codable, Sendable, Equatable, Hashable, Comparable {
    public let hour: Int
    public let minute: Int
    public let second: Int

    public init(
        hour: Int,
        minute: Int,
        second: Int = 0
    ) throws(PriceListValueError) {
        guard (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second)
        else { throw .invalidTime }
        self.hour = hour
        self.minute = minute
        self.second = second
    }

    public static func < (lhs: ServiceTime, rhs: ServiceTime) -> Bool {
        (lhs.hour, lhs.minute, lhs.second) < (rhs.hour, rhs.minute, rhs.second)
    }

    private enum CodingKeys: String, CodingKey {
        case hour, minute, second
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            hour: container.decode(Int.self, forKey: .hour),
            minute: container.decode(Int.self, forKey: .minute),
            second: container.decode(Int.self, forKey: .second)
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hour, forKey: .hour)
        try container.encode(minute, forKey: .minute)
        try container.encode(second, forKey: .second)
    }
}

/// Giorno della settimana secondo ISO 8601 (lunedì = 1, domenica = 7).
public enum ServiceWeekday: Int, Codable, Sendable, CaseIterable {
    case monday = 1
    case tuesday
    case wednesday
    case thursday
    case friday
    case saturday
    case sunday
}

/// Un listino: un insieme di prezzi che sostituisce quello di menù per una
/// fascia oraria, un canale o entrambi.
///
/// Lo store dell'app host decide quale listino valga per canale e istante. Il
/// motore conserva il valore risolto senza duplicare quella policy.
public struct PriceList: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il nome mostrato nel picker ("Pranzo", "Delivery").
    public let name: String
    /// Il canale di cui è il listino di default; `nil` se vale per tutti.
    public let channel: OrderChannel?
    /// L'inizio della fascia oraria; `nil` se il listino vale a ogni ora.
    public let activeFrom: ServiceTime?
    /// La fine della fascia oraria; `nil` insieme ad ``activeFrom``.
    public let activeTo: ServiceTime?
    /// I giorni ISO in cui vale; `nil` = tutti.
    public let weekdays: [ServiceWeekday]?
    /// `true` per il listino che vale quando nessun altro si applica.
    public let isDefault: Bool

    /// Crea un listino.
    ///
    /// Resta pubblico perché i consumer possano creare e modificare listini.
    public init(id: UUID, name: String, channel: OrderChannel? = nil,
                activeFrom: ServiceTime? = nil, activeTo: ServiceTime? = nil,
                weekdays: [ServiceWeekday]? = nil, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.channel = channel
        self.activeFrom = activeFrom
        self.activeTo = activeTo
        self.weekdays = weekdays
        self.isDefault = isDefault
    }

}

/// Il prezzo di un piatto dentro un listino.
public struct PriceListItem: Codable, Sendable, Equatable, Hashable {
    public let priceListId: UUID
    public let menuItemId: UUID
    /// Il prezzo in centesimi interi che sostituisce quello di menù.
    public let priceCents: Int

    /// Crea l'override di prezzo di un piatto su un listino.
    public init(priceListId: UUID, menuItemId: UUID, priceCents: Int) {
        self.priceListId = priceListId
        self.menuItemId = menuItemId
        self.priceCents = priceCents
    }

}

/// Applica gli override di un listino a un menù, per mostrare in sala il prezzo
/// che si pagherà davvero.
///
/// Non decide quale listino valga e non ricalcola un conto già acquisito: serve
/// solo perché il catalogo mostrato e la riga che verrà aggiunta condividano lo
/// stesso prezzo.
/// - Parameters:
///   - overrides: I prezzi del listino, per identificativo di piatto.
///   - items: Il catalogo di menù corrente.
/// - Returns: Lo stesso menù con i prezzi sostituiti dove il listino li copre.
public func applyPriceList(_ overrides: [UUID: Int], to items: [MenuItem]) -> [MenuItem] {
    guard !overrides.isEmpty else { return items }
    return items.map { item in
        guard let prezzo = overrides[item.id], prezzo != item.priceCents else { return item }
        return MenuItem(id: item.id, categoryId: item.categoryId, name: item.name,
                        priceCents: prezzo, vatRate: item.vatRate,
                        department: item.department, variants: item.variants,
                        allergens: item.allergens, soldOut: item.soldOut,
                        soldOutAt: item.soldOutAt, sort: item.sort,
                        variantGroups: item.variantGroups)
    }
}
