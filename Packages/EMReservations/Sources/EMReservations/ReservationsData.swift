public import EMEssentials
public import Foundation

/// Stable failures produced by a ``ReservationsData`` implementation.
public enum ReservationsDataFailure: Error, Sendable, Equatable {
    case cancelled
    case mutationMayHaveCommitted(String?)
    case unavailable(String?)
    case unauthenticated
    case notFound(String)
    case rejected(String)
    case invalidResponse(String)
    case backend(String?)

    public var mutationDisposition: MutationDisposition {
        if case .mutationMayHaveCommitted = self { return .mayHaveCommitted }
        return .notSent
    }
}

/// Reservation agenda reads and lifecycle mutations.
public protocol ReservationsData: Sendable {
    func agenda(day: Date) async throws(ReservationsDataFailure) -> ReservationAgenda
    func save(
        id: UUID?, customerName: String, phone: String?, startsAt: Date,
        endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
    ) async throws(ReservationsDataFailure) -> UUID
    func setStatus(id: UUID, status: ReservationStatus) async throws(ReservationsDataFailure)
    func seat(id: UUID, waiterID: UUID?) async throws(ReservationsDataFailure) -> UUID
}
