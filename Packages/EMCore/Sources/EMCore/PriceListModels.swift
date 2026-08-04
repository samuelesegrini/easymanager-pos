import Foundation

/// Un listino: un insieme di prezzi che sostituisce quello di menù per una
/// fascia oraria, un canale o entrambi.
///
/// Chi vale, dato canale e istante, lo decide il database
/// (`resolve_price_list`): qui non c'è una seconda copia di quella regola, e non
/// deve essercene una — un prezzo che nasce in due posti prima o poi nasce
/// diverso.
public struct PriceList: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il nome mostrato nel picker ("Pranzo", "Delivery").
    public let name: String
    /// Il canale di cui è il listino di default; `nil` se vale per tutti.
    public let channel: OrderChannel?
    /// L'inizio della fascia oraria come lo tiene Postgres (`"18:00:00"`);
    /// `nil` se il listino vale a ogni ora.
    public let activeFrom: String?
    /// La fine della fascia oraria; `nil` insieme ad ``activeFrom``.
    public let activeTo: String?
    /// I giorni ISO in cui vale (1 = lunedì … 7 = domenica); `nil` = tutti.
    public let weekdays: [Int]?
    /// `true` per il listino che vale quando nessun altro si applica.
    public let isDefault: Bool

    /// Crea un listino.
    public init(id: UUID, name: String, channel: OrderChannel? = nil,
                activeFrom: String? = nil, activeTo: String? = nil,
                weekdays: [Int]? = nil, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.channel = channel
        self.activeFrom = activeFrom
        self.activeTo = activeTo
        self.weekdays = weekdays
        self.isDefault = isDefault
    }

    enum CodingKeys: String, CodingKey {
        case id, name, channel, weekdays
        case activeFrom = "active_from"
        case activeTo = "active_to"
        case isDefault = "is_default"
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

    enum CodingKeys: String, CodingKey {
        case priceListId = "price_list_id"
        case menuItemId = "menu_item_id"
        case priceCents = "price_cents"
    }
}

/// Applica gli override di un listino a un menù, per mostrare in sala il prezzo
/// che si pagherà davvero.
///
/// È l'unica cosa che il client fa con i listini: **non** decide quale listino
/// valga (lo fa `resolve_price_list` sul database) e **non** ricalcola il conto
/// (i prezzi delle righe li congela `snapshot_order_line`). Serve solo perché il
/// tasto del piatto e la riga del conto dicano lo stesso numero.
/// - Parameters:
///   - overrides: I prezzi del listino, per identificativo di piatto.
///   - items: Il menù come sta a database.
/// - Returns: Lo stesso menù con i prezzi sostituiti dove il listino li copre.
public func applyPriceList(_ overrides: [UUID: Int], to items: [MenuItem]) -> [MenuItem] {
    guard !overrides.isEmpty else { return items }
    return items.map { item in
        guard let prezzo = overrides[item.id], prezzo != item.priceCents else { return item }
        return MenuItem(id: item.id, categoryId: item.categoryId, name: item.name,
                        priceCents: prezzo, vatRate: item.vatRate,
                        department: item.department, variants: item.variants,
                        allergens: item.allergens, soldOut: item.soldOut,
                        soldOutAt: item.soldOutAt, sort: item.sort)
    }
}
