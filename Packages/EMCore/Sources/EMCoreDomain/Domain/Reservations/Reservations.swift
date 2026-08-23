public import Foundation

/// Reservations and table availability for one agenda day.
public struct ReservationAgenda: Sendable, Equatable {
    public let reservations: [Reservation]
    public let tables: [TableStatus]

    public init(reservations: [Reservation], tables: [TableStatus]) {
        self.reservations = reservations
        self.tables = tables
    }
}

package protocol ReservationsBackend: Sendable {
    func day(_ date: Date) async throws(EMCoreError) -> [Reservation]
    func agenda(day: Date) async throws(EMCoreError) -> ReservationAgenda
    func save(
        id: UUID?,
        customerName: String,
        phone: String?,
        startsAt: Date,
        endsAt: Date,
        covers: Int,
        tableId: UUID?,
        note: String?,
        customerId: UUID?
    ) async throws(EMCoreError) -> UUID
    func setStatus(_ id: UUID, _ status: ReservationStatus) async throws(EMCoreError)
    func seat(_ id: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID
}

/// Reservation agenda and reservation lifecycle.
public struct Reservations: Sendable {
    private let backend: any ReservationsBackend

    package init(backend: any ReservationsBackend) {
        self.backend = backend
    }

    public func day(_ date: Date) async throws(EMCoreError) -> [Reservation] {
        try await backend.day(date)
    }

    public func agenda(day: Date) async throws(EMCoreError) -> ReservationAgenda {
        try await backend.agenda(day: day)
    }

    @discardableResult
    public func save(
        id: UUID?,
        customerName: String,
        phone: String?,
        startsAt: Date,
        endsAt: Date,
        covers: Int,
        tableId: UUID?,
        note: String?,
        customerId: UUID?
    ) async throws(EMCoreError) -> UUID {
        try await backend.save(
            id: id,
            customerName: customerName,
            phone: phone,
            startsAt: startsAt,
            endsAt: endsAt,
            covers: covers,
            tableId: tableId,
            note: note,
            customerId: customerId
        )
    }

    public func setStatus(
        _ id: UUID,
        _ status: ReservationStatus
    ) async throws(EMCoreError) {
        try await backend.setStatus(id, status)
    }

    @discardableResult
    public func seat(
        _ id: UUID,
        waiterId: UUID?
    ) async throws(EMCoreError) -> UUID {
        try await backend.seat(id, waiterId: waiterId)
    }
}
