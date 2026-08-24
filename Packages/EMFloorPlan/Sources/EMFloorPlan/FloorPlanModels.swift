public import Foundation

/// Una sala del locale (interno, dehors…), che raggruppa i tavoli sulla mappa.
public struct Room: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    /// Il nome della sala.
    public let name: String
    /// L'ordine di visualizzazione tra le sale.
    public let sort: Int
    /// Il coperto della sala, in centesimi. `open_order` lo congela
    /// sull'ordine all'apertura: cambiarlo qui non tocca i conti già aperti.
    ///
    /// Arrivata con la migrazione `00019`: assente su un database non ancora
    /// migrato significa zero, come il default della colonna.
    public private(set) var coverChargeCents: Int
    /// `true` per la sala che è il banco: i suoi tavoli sono gli slot dei conti
    /// parcheggiati, la mappa di sala non la disegna e la cassa mostra solo quelli.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    public private(set) var isCounter: Bool

    /// Crea una sala.
    public init(id: UUID, name: String, sort: Int, coverChargeCents: Int = 0,
                isCounter: Bool = false) {
        self.id = id
        self.name = name
        self.sort = sort
        self.coverChargeCents = coverChargeCents
        self.isCounter = isCounter
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, sort, coverChargeCents, isCounter
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        sort = try container.decode(Int.self, forKey: .sort)
        coverChargeCents = try container.decodeIfPresent(Int.self, forKey: .coverChargeCents) ?? 0
        isCounter = try container.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(sort, forKey: .sort)
        try container.encode(coverChargeCents, forKey: .coverChargeCents)
        try container.encode(isCounter, forKey: .isCounter)
    }

}

/// Lo stato di un tavolo sulla mappa della sala: posizione, capienza e occupazione.
///
/// È una vista di sola lettura (la tabella `table_status`) che fonde l'anagrafica
/// del tavolo con l'eventuale ordine aperto. La usa il pacchetto `FloorPlanManager`
/// per disegnare la sala; ``occupied`` distingue un tavolo libero da uno con un
/// conto in corso.
public struct FloorTable: Codable, Sendable, Identifiable, Equatable, Hashable {
    /// L'identificativo del tavolo. Vale anche come ``id`` (`Identifiable`).
    public let tableId: UUID
    /// La ``Room`` a cui il tavolo appartiene.
    public let roomId: UUID
    /// Il nome del tavolo (per esempio `"12"` o `"Bancone"`).
    public let name: String
    /// Il numero di posti nominali.
    public let seats: Int
    /// La posizione X sulla mappa della sala.
    public let posX: Double
    /// La posizione Y sulla mappa della sala.
    public let posY: Double
    /// La forma del tavolo da disegnare (per esempio `"square"`, `"round"`).
    public let shape: String
    /// L'ordine aperto sul tavolo, se occupato; `nil` se libero.
    public let orderId: UUID?
    /// I coperti effettivi, quando il tavolo è occupato.
    public let covers: Int?
    /// L'istante di apertura del conto, quando il tavolo è occupato.
    public let openedAt: Date?
    /// `true` se il tavolo ha un conto aperto.
    public let occupied: Bool
    /// L'orario della prossima prenotazione vicina, se il tavolo ne ha una.
    /// `nil` quando non c'è nulla in arrivo nelle prossime ore.
    public let reservedAt: Date?
    /// Il nome su cui è la prenotazione, per il badge in mappa.
    public let reservedName: String?
    /// Quanti piatti di questo tavolo sono pronti al passe e aspettano di essere
    /// ritirati. È il ritorno della cucina verso la sala (spec §5 flusso 2).
    ///
    /// Arrivata con la migrazione `00013`: assente significa zero.
    public private(set) var readyCount: Int
    /// `true` se questo "tavolo" è uno slot di banco: non compare sulla mappa di
    /// sala, e in cassa è un conto parcheggiato. Viene dalla ``Room``.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    public private(set) var isCounter: Bool

    public var id: UUID { tableId }

    /// Crea lo stato di un tavolo.
    ///
    /// I due parametri di prenotazione sono in coda e opzionali: chi costruisce un
    /// `FloorTable` senza pensare all'agenda (preview, widget) resta valido.
    public init(tableId: UUID, roomId: UUID, name: String, seats: Int,
                posX: Double, posY: Double, shape: String, orderId: UUID?,
                covers: Int?, openedAt: Date?, occupied: Bool,
                reservedAt: Date? = nil, reservedName: String? = nil,
                readyCount: Int = 0, isCounter: Bool = false) {
        self.tableId = tableId
        self.roomId = roomId
        self.name = name
        self.seats = seats
        self.posX = posX
        self.posY = posY
        self.shape = shape
        self.orderId = orderId
        self.covers = covers
        self.openedAt = openedAt
        self.occupied = occupied
        self.reservedAt = reservedAt
        self.reservedName = reservedName
        self.readyCount = readyCount
        self.isCounter = isCounter
    }

    private enum CodingKeys: String, CodingKey {
        case tableId, roomId, name, seats, posX, posY, shape, orderId, covers
        case openedAt, occupied, reservedAt, reservedName, readyCount, isCounter
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tableId = try container.decode(UUID.self, forKey: .tableId)
        roomId = try container.decode(UUID.self, forKey: .roomId)
        name = try container.decode(String.self, forKey: .name)
        seats = try container.decode(Int.self, forKey: .seats)
        posX = try container.decode(Double.self, forKey: .posX)
        posY = try container.decode(Double.self, forKey: .posY)
        shape = try container.decode(String.self, forKey: .shape)
        orderId = try container.decodeIfPresent(UUID.self, forKey: .orderId)
        covers = try container.decodeIfPresent(Int.self, forKey: .covers)
        openedAt = try container.decodeIfPresent(Date.self, forKey: .openedAt)
        occupied = try container.decode(Bool.self, forKey: .occupied)
        reservedAt = try container.decodeIfPresent(Date.self, forKey: .reservedAt)
        reservedName = try container.decodeIfPresent(String.self, forKey: .reservedName)
        readyCount = try container.decodeIfPresent(Int.self, forKey: .readyCount) ?? 0
        isCounter = try container.decodeIfPresent(Bool.self, forKey: .isCounter) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tableId, forKey: .tableId)
        try container.encode(roomId, forKey: .roomId)
        try container.encode(name, forKey: .name)
        try container.encode(seats, forKey: .seats)
        try container.encode(posX, forKey: .posX)
        try container.encode(posY, forKey: .posY)
        try container.encode(shape, forKey: .shape)
        try container.encodeIfPresent(orderId, forKey: .orderId)
        try container.encodeIfPresent(covers, forKey: .covers)
        try container.encodeIfPresent(openedAt, forKey: .openedAt)
        try container.encode(occupied, forKey: .occupied)
        try container.encodeIfPresent(reservedAt, forKey: .reservedAt)
        try container.encodeIfPresent(reservedName, forKey: .reservedName)
        try container.encode(readyCount, forKey: .readyCount)
        try container.encode(isCounter, forKey: .isCounter)
    }

}

#if DEBUG
public extension Room {
    static let previewSala = Room(id: UUID(), name: "Sala", sort: 0)
    static let previewDehors = Room(id: UUID(), name: "Dehors", sort: 1)
}

public extension FloorTable {
    static func preview(
        _ name: String,
        seats: Int,
        occupied: Bool,
        covers: Int? = nil,
        room: UUID = Room.previewSala.id,
        isCounter: Bool = false
    ) -> FloorTable {
        FloorTable(
            tableId: UUID(), roomId: room, name: name, seats: seats,
            posX: 0, posY: 0, shape: "square",
            orderId: occupied ? UUID() : nil,
            covers: occupied ? (covers ?? seats) : nil,
            openedAt: occupied ? Date() : nil,
            occupied: occupied,
            isCounter: isCounter
        )
    }

    static let previewMix: [FloorTable] = [
        .preview("1", seats: 2, occupied: false),
        .preview("2", seats: 4, occupied: true, covers: 3),
        .preview("3", seats: 4, occupied: false),
        .preview("4", seats: 6, occupied: true, covers: 6),
        .preview("5", seats: 2, occupied: false),
    ]
}
#endif
