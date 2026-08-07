import Foundation

/// Il ruolo operativo di una postazione, che ne determina le schermate disponibili.
public enum StationRole: String, Codable, Sendable, CaseIterable {
    /// Cassa: conti, incassi e chiusure.
    case cassa
    /// Sala: presa comande ai tavoli.
    case sala
    /// Cucina: monitor delle comande in preparazione.
    case cucina
    /// Amministrazione: configurazione di menù, dispositivi e personale.
    case admin
}

/// Una postazione fisica del locale (un iPad in cassa, in sala, in cucina…).
///
/// Corrisponde a una riga della tabella `stations`. Il suo ``role`` decide cosa
/// mostra l'app; l'associazione con l'utente di autenticazione è in ``authUserId``.
public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome mostrato all'operatore (per esempio `"Cassa 1"`).
    public let name: String
    /// Il ruolo operativo della postazione.
    public let role: StationRole
    /// Il reparto di competenza, quando il ruolo ne prevede uno (per esempio la cucina).
    public let department: String?
    /// L'utente di autenticazione Supabase legato a questa postazione, se accreditata.
    public let authUserId: UUID?
    /// L'istante di creazione della postazione.
    public let createdAt: Date
    /// Se questa postazione fa sentire i suoni di avviso.
    public let soundEnabled: Bool
    /// Se questa postazione vibra — dove c'è un motore che lo permetta.
    public let hapticsEnabled: Bool
    /// Il volume degli avvisi, da 0 a 100.
    public let soundVolume: Int

    enum CodingKeys: String, CodingKey {
        case id, name, role, department
        case authUserId = "auth_user_id"
        case createdAt = "created_at"
        case soundEnabled = "sound_enabled"
        case hapticsEnabled = "haptics_enabled"
        case soundVolume = "sound_volume"
    }

    /// Crea una postazione.
    ///
    /// I tre parametri del feedback hanno un default: chi costruisce una
    /// `Station` senza pensarci (preview, test) non deve sapere che esistono.
    public init(id: UUID, name: String, role: StationRole, department: String?,
                authUserId: UUID?, createdAt: Date,
                soundEnabled: Bool = true, hapticsEnabled: Bool = true,
                soundVolume: Int = 80) {
        self.id = id
        self.name = name
        self.role = role
        self.department = department
        self.authUserId = authUserId
        self.createdAt = createdAt
        self.soundEnabled = soundEnabled
        self.hapticsEnabled = hapticsEnabled
        self.soundVolume = soundVolume
    }

    /// Le tre colonne del feedback sono arrivate con la migrazione `00027`:
    /// contro un database non ancora migrato mancano dal payload, e la
    /// postazione deve partire lo stesso invece di non configurarsi affatto.
    /// I default sono quelli della colonna.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        role = try c.decode(StationRole.self, forKey: .role)
        department = try c.decodeIfPresent(String.self, forKey: .department)
        authUserId = try c.decodeIfPresent(UUID.self, forKey: .authUserId)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? true
        hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        soundVolume = try c.decodeIfPresent(Int.self, forKey: .soundVolume) ?? 80
    }
}

/// Un membro del personale, con i suoi permessi operativi.
///
/// Si autentica al proprio turno con un PIN, verificato da ``PinService``. Il PIN
/// non è mai in questo modello: vive solo lato server.
// Hashable perché la UnlockView (Task 9) lo usa come tag di un Picker.
public struct Staff: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    /// Il nome mostrato in sceltapersona e sulle comande.
    public let name: String
    /// I permessi concessi (per esempio `["cassa"]`, `["sala"]`).
    public let permissions: [String]
    /// `false` per chi non è più in forza: resta a database ma non compare nelle scelte.
    public let active: Bool
}

/// Una categoria di menù (Antipasti, Primi…), usata per raggruppare i piatti.
public struct MenuCategory: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome della categoria.
    public let name: String
    /// L'ordine di visualizzazione; valori più bassi vengono prima.
    public let sort: Int

    /// Crea una categoria di menù.
    public init(id: UUID, name: String, sort: Int) {
        self.id = id
        self.name = name
        self.sort = sort
    }
}

/// Un piatto o una bevanda a listino.
///
/// Il prezzo è in centesimi interi (``priceCents``), come tutto il denaro
/// dell'app; il ``department`` indirizza la comanda alla stampante giusta, e le
/// ``variants`` ne modificano il prezzo quando vengono scelte.
public struct MenuItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// La ``MenuCategory`` a cui appartiene il piatto.
    public let categoryId: UUID
    /// Il nome del piatto.
    public let name: String
    /// Il prezzo base in centesimi interi.
    public let priceCents: Int
    /// L'aliquota IVA in **percentuale**: `10.0` per il 10%, non `0.10`.
    ///
    /// È la forma in cui la tiene il database (`menu_items.vat_rate numeric(4,2)`)
    /// ed è quella che `EMCheckout/FiscalMapping` si aspetta per scegliere il
    /// reparto fiscale. Scriverla come frazione fa cadere ogni piatto sul
    /// reparto di default e sbaglia lo scontrino: è già successo due volte.
    public let vatRate: Double
    /// Il reparto di produzione (cucina, bar…), che decide la stampante di comanda.
    public let department: String
    /// Le varianti selezionabili, ciascuna con il proprio scarto di prezzo.
    public let variants: [Variant]
    /// Gli allergeni dichiarati, dall'elenco di legge.
    public let allergens: [Allergen]
    /// `true` se il piatto è (o è stato) segnato esaurito. Non guarda il giorno:
    /// per sapere se è esaurito *oggi* serve ``isSoldOut``.
    public let soldOut: Bool
    /// Quando il piatto è stato segnato esaurito; `nil` se non lo è mai stato
    /// o se è stato riattivato.
    public let soldOutAt: Date?
    /// L'ordine di visualizzazione all'interno della categoria.
    public let sort: Int

    /// Crea un piatto a listino.
    public init(id: UUID, categoryId: UUID, name: String, priceCents: Int,
                vatRate: Double, department: String, variants: [Variant],
                allergens: [Allergen], soldOut: Bool, soldOutAt: Date? = nil, sort: Int) {
        self.id = id
        self.categoryId = categoryId
        self.name = name
        self.priceCents = priceCents
        self.vatRate = vatRate
        self.department = department
        self.variants = variants
        self.allergens = allergens
        self.soldOut = soldOut
        self.soldOutAt = soldOutAt
        self.sort = sort
    }

    /// `true` se il piatto è esaurito **oggi**.
    ///
    /// L'esaurito è di giornata: un piatto finito stasera torna in menù
    /// domattina da solo, senza che nessuno lo riattivi a mano. Stessa regola
    /// della funzione SQL `is_sold_out()` (migrazione `00014`) — se una delle
    /// due cambia, va cambiata anche l'altra:
    ///
    /// `sold_out AND (sold_out_at IS NULL OR stessa data di oggi a Europe/Rome)`
    ///
    /// Il caso `sold_out_at IS NULL` con `soldOut` vero non dovrebbe capitare
    /// (ci pensa il trigger `stamp_sold_out_at` lato server), ma se capita si
    /// tiene il piatto fuori menù — l'errore che costa meno — anziché farlo
    /// vendibile per una svista di dati.
    public var isSoldOut: Bool {
        guard soldOut else { return false }
        guard let soldOutAt else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome") ?? .current
        return calendar.isDateInToday(soldOutAt)
    }

    /// Una variante di un piatto (per esempio «senza cipolla», «porzione doppia»).
    public struct Variant: Codable, Sendable, Equatable, Hashable {
        /// L'etichetta della variante.
        public let name: String
        /// Lo scarto di prezzo in centesimi, sommato al prezzo base; può essere `0` o negativo.
        public let priceDeltaCents: Int

        /// Crea una variante con la sua etichetta e il suo scarto di prezzo.
        public init(name: String, priceDeltaCents: Int) {
            self.name = name
            self.priceDeltaCents = priceDeltaCents
        }

        enum CodingKeys: String, CodingKey {
            case name
            case priceDeltaCents = "price_delta_cents"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, department, variants, allergens, sort
        case categoryId = "category_id"
        case priceCents = "price_cents"
        case vatRate = "vat_rate"
        case soldOut = "sold_out"
        case soldOutAt = "sold_out_at"
    }
}

#if DEBUG
// Dati finti per le preview. Vivono qui perché il memberwise init di queste
// struct è internal: senza, il target App non potrebbe costruirsele.
public extension Station {
    static let previewCassa = Station(
        id: UUID(), name: "Cassa 1", role: .cassa, department: nil,
        authUserId: nil, createdAt: Date())
    static let previewSala = Station(
        id: UUID(), name: "Sala 1", role: .sala, department: nil,
        authUserId: nil, createdAt: Date())
    static let previewAdmin = Station(
        id: UUID(), name: "Admin", role: .admin, department: nil,
        authUserId: nil, createdAt: Date())
}

public extension Staff {
    static let previewMario = Staff(
        id: UUID(), name: "Mario", permissions: ["cassa"], active: true)
    static let previewList = [
        previewMario,
        Staff(id: UUID(), name: "Giulia", permissions: ["sala"], active: true),
        Staff(id: UUID(), name: "Ahmed", permissions: ["cucina"], active: true),
    ]
}

// ID stabili così i piatti puntano alla loro categoria senza inventarsi UUID.
public extension MenuCategory {
    static let previewAntipasti = MenuCategory(id: UUID(), name: "Antipasti", sort: 0)
    static let previewPrimi = MenuCategory(id: UUID(), name: "Primi", sort: 1)
    static let previewList = [previewAntipasti, previewPrimi]
}

public extension MenuItem {
    static let previewList: [MenuItem] = [
        MenuItem(id: UUID(), categoryId: MenuCategory.previewAntipasti.id,
                 name: "Bruschetta", priceCents: 600, vatRate: 10, department: "cucina",
                 variants: [], allergens: [.glutine], soldOut: false, sort: 0),
        MenuItem(id: UUID(), categoryId: MenuCategory.previewAntipasti.id,
                 name: "Tagliere misto", priceCents: 1400, vatRate: 10, department: "cucina",
                 variants: [.init(name: "Porzione doppia", priceDeltaCents: 500)],
                 allergens: [.latte], soldOut: false, sort: 1),
        MenuItem(id: UUID(), categoryId: MenuCategory.previewPrimi.id,
                 name: "Carbonara", priceCents: 1200, vatRate: 10, department: "cucina",
                 variants: [.init(name: "Senza guanciale", priceDeltaCents: 0),
                            .init(name: "Extra pecorino", priceDeltaCents: 200)],
                 allergens: [.uova, .glutine], soldOut: false, sort: 0),
        MenuItem(id: UUID(), categoryId: MenuCategory.previewPrimi.id,
                 name: "Gnocchi (finiti)", priceCents: 1100, vatRate: 10, department: "cucina",
                 variants: [], allergens: [], soldOut: true, soldOutAt: .now, sort: 1),
    ]
    /// Piatto con varianti, per la scheda di configurazione.
    static var previewWithVariants: MenuItem { previewList[2] }
    static var previewPlain: MenuItem { previewList[0] }
}
#endif

/// Decoder allineato al formato date/JSON di PostgREST.
public let emJSONDecoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .custom { decoder in
        let s = try decoder.singleValueContainer().decode(String.self)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: s) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: s) { return date }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                debugDescription: "Data non ISO8601: \(s)"))
    }
    return d
}()
