import Foundation
import EMCoreDomain
import EMReservations

/// Le prenotazioni di EMCore viste dal pacchetto agenda.
struct EMCoreReservationsData: ReservationsData {
    let reservations: Reservations

    func agenda(day: Date) async throws(ReservationsDataFailure) -> EMReservations.ReservationAgenda {
        try await ReservationsDataFailure.translating {
            EMReservations.ReservationAgenda(try await reservations.agenda(day: day))
        }
    }

    func save(
        id: UUID?, customerName: String, phone: String?, startsAt: Date,
        endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
    ) async throws(ReservationsDataFailure) -> UUID {
        try await ReservationsDataFailure.translating {
            try await reservations.save(
                id: id, customerName: customerName, phone: phone,
                startsAt: startsAt, endsAt: endsAt, covers: covers,
                tableId: tableId, note: note, customerId: customerId
            )
        }
    }

    func setStatus(
        id: UUID, status: EMReservations.ReservationStatus
    ) async throws(ReservationsDataFailure) {
        try await ReservationsDataFailure.translating {
            try await reservations.setStatus(id, EMCoreDomain.ReservationStatus(status))
        }
    }

    func seat(id: UUID, waiterID: UUID?) async throws(ReservationsDataFailure) -> UUID {
        try await ReservationsDataFailure.translating { try await reservations.seat(id, waiterId: waiterID) }
    }

    func stays() async throws(ReservationsDataFailure) -> [ReservationStay] {
        try await ReservationsDataFailure.translating {
            // L'agenda propone la durata prima che si scelga il tavolo: valgono le
            // fasce di tutto il locale, non quelle di una sala.
            try await reservations.stays().filter { $0.roomId == nil }.map {
                ReservationStay(minCovers: $0.minCovers, minutes: $0.minutes)
            }
        }
    }
}

extension ReservationsDataFailure: EMCorePersistenceFailure {}

extension EMReservations.Reservation {
    init(_ value: EMCoreDomain.Reservation) {
        self.init(
            id: value.id,
            customerName: value.customerName,
            phone: value.phone,
            startsAt: value.startsAt,
            endsAt: value.endsAt,
            covers: value.covers,
            tableId: value.tableId,
            tableName: value.tableName,
            status: EMReservations.ReservationStatus(value.status),
            note: value.note,
            customerId: value.customerId,
            orderId: value.orderId,
            externalSource: value.externalSource
        )
    }
}

extension EMReservations.ReservationAgenda {
    init(_ value: EMCoreDomain.ReservationAgenda) {
        self.init(
            reservations: value.reservations.map { EMReservations.Reservation($0) },
            tables: value.tables.map {
                EMReservations.ReservationTable(tableId: $0.tableId, name: $0.name, seats: $0.seats)
            }
        )
    }
}

extension EMReservations.ReservationStatus {
    init(_ value: EMCoreDomain.ReservationStatus) {
        switch value {
        case .attesa: self = .attesa
        case .confermata: self = .confermata
        case .arrivata: self = .arrivata
        case .noShow: self = .noShow
        case .disdetta: self = .disdetta
        }
    }
}

extension EMCoreDomain.ReservationStatus {
    init(_ value: EMReservations.ReservationStatus) {
        switch value {
        case .attesa: self = .attesa
        case .confermata: self = .confermata
        case .arrivata: self = .arrivata
        case .noShow: self = .noShow
        case .disdetta: self = .disdetta
        }
    }
}

