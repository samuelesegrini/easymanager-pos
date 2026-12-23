public import Foundation

/// The table information required while editing a reservation.
public struct ReservationTable: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let tableId: UUID
    public let name: String
    public let seats: Int

    public var id: UUID { tableId }

    public init(tableId: UUID, name: String, seats: Int) {
        self.tableId = tableId
        self.name = name
        self.seats = seats
    }
}

/// A coherent agenda read for one day.
public struct ReservationAgenda: Sendable, Equatable {
    public let reservations: [Reservation]
    public let tables: [ReservationTable]

    public init(reservations: [Reservation], tables: [ReservationTable]) {
        self.reservations = reservations
        self.tables = tables
    }
}

/// Quanto resta al tavolo un gruppo da ``minCovers`` coperti in su.
public struct ReservationStay: Sendable, Equatable {
    public let minCovers: Int
    public let minutes: Int

    public init(minCovers: Int, minutes: Int) {
        self.minCovers = minCovers
        self.minutes = minutes
    }
}

extension [ReservationStay] {
    /// La durata per un gruppo: quella della riga col numero di coperti più alto
    /// che non supera il suo. Due ore se nessuna riga lo riguarda.
    public func minutes(covers: Int) -> Int {
        filter { $0.minCovers <= covers }.max { $0.minCovers < $1.minCovers }?.minutes ?? 120
    }
}

/// Lo stato di una prenotazione dal momento in cui si prende al servizio.
public enum ReservationStatus: String, Codable, Sendable, CaseIterable {
    /// Presa, non ancora confermata col cliente.
    case attesa
    /// Confermata.
    case confermata
    /// Il cliente è arrivato e si è accomodato.
    case arrivata
    /// Non si è presentato.
    case noShow = "no_show"
    /// Il cliente ha disdetto: il tavolo è libero e non risulta un'assenza.
    case disdetta

    // Nessuna etichetta da mostrare qui: EMCore è il livello dei dati e non ha un
    // catalogo di stringhe, quindi un testo definito qui non sarebbe traducibile.
    // L'etichetta la costruisce chi disegna (vedi `EMReservations`).

    /// `true` se la prenotazione occupa ancora il suo slot: è la stessa condizione
    /// del vincolo anti-sovrapposizione sul database.
    public var occupiesSlot: Bool { self != .noShow && self != .disdetta }
}

/// Una prenotazione in agenda (vista `reservations_day`).
public struct Reservation: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    /// Il nome su cui è presa la prenotazione.
    public let customerName: String
    public let phone: String?
    /// L'inizio della finestra occupata.
    public let startsAt: Date
    /// La fine: su `[startsAt, endsAt)` il database impedisce le sovrapposizioni
    /// sullo stesso tavolo.
    public let endsAt: Date
    /// I coperti attesi.
    public let covers: Int
    /// Il tavolo assegnato, se già scelto.
    public let tableId: UUID?
    /// Il nome del tavolo, per l'agenda.
    public let tableName: String?
    public let status: ReservationStatus
    public let note: String?
    /// Il cliente loyalty collegato, se riconosciuto.
    public let customerId: UUID?
    /// L'ordine aperto all'arrivo.
    public let orderId: UUID?
    /// Il portale da cui arriva (`thefork`, `google`); `nil` se presa dal locale.
    public let externalSource: String?

    public init(id: UUID, customerName: String, phone: String?, startsAt: Date, endsAt: Date,
                covers: Int, tableId: UUID?, tableName: String?, status: ReservationStatus,
                note: String?, customerId: UUID?, orderId: UUID?,
                externalSource: String? = nil) {
        self.id = id
        self.customerName = customerName
        self.phone = phone
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.covers = covers
        self.tableId = tableId
        self.tableName = tableName
        self.status = status
        self.note = note
        self.customerId = customerId
        self.orderId = orderId
        self.externalSource = externalSource
    }

}
