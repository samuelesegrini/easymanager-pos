public import Foundation

/// Quanto resta un gruppo, per fascia di coperti (`stay_estimates`, `00054`).
public struct StayEstimate: Codable, Sendable, Equatable {
    /// Da quanti coperti vale la fascia: 1, 3, 5 o 7.
    public let minCovers: Int
    /// La sala a cui si riferisce; `nil` = tutte.
    public let roomId: UUID?
    public let minutes: Int
    /// I conti veri da cui viene, negli ultimi novanta giorni.
    public let samples: Int
    /// `true` se l'ha scritta il locale invece di misurarla.
    public let manual: Bool

    public init(minCovers: Int, roomId: UUID? = nil, minutes: Int, samples: Int = 0, manual: Bool = false) {
        self.minCovers = minCovers
        self.roomId = roomId
        self.minutes = minutes
        self.samples = samples
        self.manual = manual
    }
}

/// Un gruppo in lista d'attesa, con il tavolo che gli si propone.
public struct WaitlistEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let name: String
    public let covers: Int
    public let phone: String?
    public let note: String?
    public let createdAt: Date
    /// Il tavolo proposto; `nil` se nessuno basta o si libera in tempo.
    public let tableId: UUID?
    public let tableName: String?
    /// Quando il tavolo dovrebbe essere libero.
    public let freeAt: Date?
    /// `true` se è libero già adesso.
    public let tableFree: Bool
    public let needsCleaning: Bool

    public init(
        id: UUID, name: String, covers: Int, phone: String? = nil, note: String? = nil,
        createdAt: Date, tableId: UUID? = nil, tableName: String? = nil, freeAt: Date? = nil,
        tableFree: Bool = false, needsCleaning: Bool = false
    ) {
        self.id = id
        self.name = name
        self.covers = covers
        self.phone = phone
        self.note = note
        self.createdAt = createdAt
        self.tableId = tableId
        self.tableName = tableName
        self.freeAt = freeAt
        self.tableFree = tableFree
        self.needsCleaning = needsCleaning
    }
}

/// Una riga del foglio del servizio: chi arriva e che cosa serve saperne.
public struct ServiceSheetRow: Codable, Sendable, Equatable, Identifiable {
    public let reservationId: UUID
    public let startsAt: Date
    public let customerName: String
    public let covers: Int
    public let roomName: String?
    public let tableName: String?
    public let seats: Int?
    public let status: ReservationStatus
    public let note: String?
    public let orderId: UUID?
    public let customerId: UUID?
    public let tags: [String]
    public let allergies: String?
    public let profileNote: String?
    /// Le volte che è già venuto.
    public let visits: Int

    public var id: UUID { reservationId }

    public init(
        reservationId: UUID, startsAt: Date, customerName: String, covers: Int,
        roomName: String? = nil, tableName: String? = nil, seats: Int? = nil,
        status: ReservationStatus = .confermata, note: String? = nil, orderId: UUID? = nil,
        customerId: UUID? = nil, tags: [String] = [], allergies: String? = nil,
        profileNote: String? = nil, visits: Int = 0
    ) {
        self.reservationId = reservationId
        self.startsAt = startsAt
        self.customerName = customerName
        self.covers = covers
        self.roomName = roomName
        self.tableName = tableName
        self.seats = seats
        self.status = status
        self.note = note
        self.orderId = orderId
        self.customerId = customerId
        self.tags = tags
        self.allergies = allergies
        self.profileNote = profileNote
        self.visits = visits
    }
}

/// Chi è seduto a un conto, se è arrivato con una prenotazione.
public struct SeatedGuest: Codable, Sendable, Equatable {
    public let customerName: String
    public let note: String?
    public let customerId: UUID?
    public let tags: [String]
    public let allergies: String?
    public let profileNote: String?
    public let visits: Int

    public init(
        customerName: String, note: String? = nil, customerId: UUID? = nil, tags: [String] = [],
        allergies: String? = nil, profileNote: String? = nil, visits: Int = 0
    ) {
        self.customerName = customerName
        self.note = note
        self.customerId = customerId
        self.tags = tags
        self.allergies = allergies
        self.profileNote = profileNote
        self.visits = visits
    }
}
