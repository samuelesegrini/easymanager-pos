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

    // Nessuna etichetta da mostrare qui: EMCore è il livello dei dati e non ha un
    // catalogo di stringhe, quindi un testo definito qui non sarebbe traducibile.
    // L'etichetta la costruisce chi disegna (vedi `EMReservations`).

    /// `true` se la prenotazione occupa ancora il suo slot: è la stessa condizione
    /// del vincolo anti-sovrapposizione sul database.
    public var occupiesSlot: Bool { self != .noShow }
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

#if DEBUG
public extension Reservation {
    /// Una prenotazione finta per preview e test di logica.
    static func preview(_ name: String, at start: Date, hours: Double = 2,
                        covers: Int = 2, table: String? = "1",
                        status: ReservationStatus = .attesa) -> Reservation {
        Reservation(id: UUID(), customerName: name, phone: "333 1234567",
                    startsAt: start, endsAt: start.addingTimeInterval(hours * 3600),
                    covers: covers, tableId: table == nil ? nil : UUID(),
                    tableName: table, status: status, note: nil,
                    customerId: nil, orderId: nil)
    }

    /// Un servizio finto: quattro prenotazioni sparse nella serata.
    static var previewSera: [Reservation] {
        let base = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: Date()) ?? Date()
        return [
            .preview("Rossi", at: base, covers: 4, table: "1"),
            .preview("Bianchi", at: base.addingTimeInterval(1800), covers: 2, table: "2",
                     status: .confermata),
            .preview("Verdi", at: base.addingTimeInterval(3600), covers: 6, table: nil),
            .preview("Neri", at: base.addingTimeInterval(5400), covers: 2, table: "D1",
                     status: .arrivata),
        ]
    }
}
#endif
