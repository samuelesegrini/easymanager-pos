public import Foundation
public import EMCore

public enum ReservationsDataFailure: Error, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String)
    case rejected(String)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }

    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode)
        case .cancelled:
            self = .cancelled
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .forbidden:
            self = .rejected("forbidden")
        default:
            self = .unavailable(String(describing: error))
        }
    }
}

public protocol ReservationsData: Sendable {
    func agenda(day: Date) async throws(ReservationsDataFailure) -> ReservationAgenda
    func save(
        id: UUID?, customerName: String, phone: String?, startsAt: Date,
        endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
    ) async throws(ReservationsDataFailure) -> UUID
    func setStatus(id: UUID, status: ReservationStatus) async throws(ReservationsDataFailure)
    func seat(id: UUID, waiterID: UUID?) async throws(ReservationsDataFailure) -> UUID
}

public struct EMCoreReservationsData: ReservationsData {
    private let reservations: Reservations

    public init(reservations: Reservations) { self.reservations = reservations }

    public func agenda(day: Date) async throws(ReservationsDataFailure) -> ReservationAgenda {
        try await translate { try await reservations.agenda(day: day) }
    }

    public func save(
        id: UUID?, customerName: String, phone: String?, startsAt: Date,
        endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
    ) async throws(ReservationsDataFailure) -> UUID {
        try await translate {
            try await reservations.save(
                id: id, customerName: customerName, phone: phone,
                startsAt: startsAt, endsAt: endsAt, covers: covers,
                tableId: tableId, note: note, customerId: customerId
            )
        }
    }

    public func setStatus(
        id: UUID,
        status: ReservationStatus
    ) async throws(ReservationsDataFailure) {
        try await translate { try await reservations.setStatus(id, status) }
    }

    public func seat(
        id: UUID,
        waiterID: UUID?
    ) async throws(ReservationsDataFailure) -> UUID {
        try await translate { try await reservations.seat(id, waiterId: waiterID) }
    }

    private func translate<Value: Sendable>(
        _ operation: () async throws -> Value
    ) async throws(ReservationsDataFailure) -> Value {
        do {
            return try await operation()
        } catch let error as EMCoreError {
            throw ReservationsDataFailure(error)
        } catch {
            throw .unavailable(String(describing: error))
        }
    }
}
