import Foundation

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
    @SinceMigration public private(set) var coverChargeCents: Int
    /// `true` per la sala che è il banco: i suoi tavoli sono gli slot dei conti
    /// parcheggiati, la mappa di sala non la disegna e la cassa mostra solo quelli.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    @SinceMigration public private(set) var isCounter: Bool

    /// Crea una sala.
    public init(id: UUID, name: String, sort: Int, coverChargeCents: Int = 0,
                isCounter: Bool = false) {
        self.id = id
        self.name = name
        self.sort = sort
        self.coverChargeCents = coverChargeCents
        self.isCounter = isCounter
    }

}

/// Lo stato di un tavolo sulla mappa della sala: posizione, capienza e occupazione.
///
/// È una vista di sola lettura (la tabella `table_status`) che fonde l'anagrafica
/// del tavolo con l'eventuale ordine aperto. La usa il pacchetto `FloorPlanManager`
/// per disegnare la sala; ``occupied`` distingue un tavolo libero da uno con un
/// conto in corso.
public struct TableStatus: Codable, Sendable, Identifiable, Equatable, Hashable {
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
    @SinceMigration public private(set) var readyCount: Int
    /// `true` se questo "tavolo" è uno slot di banco: non compare sulla mappa di
    /// sala, e in cassa è un conto parcheggiato. Viene dalla ``Room``.
    ///
    /// Arrivata con la migrazione `00019`: assente significa «non è un banco».
    @SinceMigration public private(set) var isCounter: Bool

    public var id: UUID { tableId }

    /// Crea lo stato di un tavolo.
    ///
    /// I due parametri di prenotazione sono in coda e opzionali: chi costruisce un
    /// `TableStatus` senza pensare all'agenda (preview, widget) resta valido.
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

}
