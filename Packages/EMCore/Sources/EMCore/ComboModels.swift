import Foundation

/// Un gruppo di scelta dentro un menù composto ("Base", "Primo", "Salsa").
///
/// La cardinalità è un **dato**, non una categoria di prodotto: `min = max = 1`
/// fa il menù fisso (un primo, obbligatorio), `min = 0, max = 5` fa il poke. È
/// questo che permette allo stesso meccanismo di coprire ogni tipo di locale
/// senza casi speciali nel codice.
public struct ComboGroup: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il piatto "contenitore" a cui il gruppo appartiene.
    public let menuItemId: UUID
    public let name: String
    /// Quante scelte servono come minimo; `0` rende il gruppo facoltativo.
    public let minChoices: Int
    /// Quante se ne possono fare al massimo.
    public let maxChoices: Int
    public let sort: Int

    public init(id: UUID, menuItemId: UUID, name: String,
                minChoices: Int = 1, maxChoices: Int = 1, sort: Int = 0) {
        self.id = id
        self.menuItemId = menuItemId
        self.name = name
        self.minChoices = minChoices
        self.maxChoices = maxChoices
        self.sort = sort
    }

    enum CodingKeys: String, CodingKey {
        case id, name, sort
        case menuItemId = "menu_item_id"
        case minChoices = "min_choices"
        case maxChoices = "max_choices"
    }

    /// La regola del gruppo in italiano, per il piede della sezione: «Scegli 1»,
    /// «Scegli da 2 a 5», «Fino a 3, facoltativo».
    public var regola: String {
        if minChoices == maxChoices {
            return String(localized: "Scegli \(minChoices)", bundle: .module)
        }
        if minChoices == 0 {
            return String(localized: "Fino a \(maxChoices), facoltativo", bundle: .module)
        }
        return String(localized: "Scegli da \(minChoices) a \(maxChoices)", bundle: .module)
    }
}

/// Un'opzione dentro un gruppo: un piatto vero, con l'eventuale supplemento.
///
/// Punta a un ``MenuItem`` e non a una stringa proprio perché così il reparto di
/// produzione e la ricetta di magazzino continuano a valere senza duplicati: la
/// comanda va alla stampante giusta e lo scarico scatta sugli ingredienti veri.
public struct ComboOption: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public let groupId: UUID
    /// Il piatto scelto come opzione.
    public let menuItemId: UUID
    /// Il supplemento in centesimi; `0` per le opzioni comprese nel prezzo.
    public let priceDeltaCents: Int

    public init(id: UUID, groupId: UUID, menuItemId: UUID, priceDeltaCents: Int = 0) {
        self.id = id
        self.groupId = groupId
        self.menuItemId = menuItemId
        self.priceDeltaCents = priceDeltaCents
    }

    enum CodingKeys: String, CodingKey {
        case id
        case groupId = "group_id"
        case menuItemId = "menu_item_id"
        case priceDeltaCents = "price_delta_cents"
    }
}

/// Una scelta fatta su un menù composto, come viaggia verso il server.
///
/// Il server la rivalida e ricalcola il supplemento da sé (`combo_delta`): quello
/// che il client manda è *cosa* è stato scelto, non quanto costa.
public struct ComboChoice: Codable, Sendable, Equatable, Hashable {
    public let groupId: UUID
    public let menuItemId: UUID

    public init(groupId: UUID, menuItemId: UUID) {
        self.groupId = groupId
        self.menuItemId = menuItemId
    }

    enum CodingKeys: String, CodingKey {
        case groupId = "group_id"
        case menuItemId = "menu_item_id"
    }
}
