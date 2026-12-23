public import Foundation
public import EMReservations

/// Un'agenda che tiene tutto in memoria.
///
/// L'adapter deterministico del pacchetto, spedito invece che nascosto: chi
/// integra EMReservations prova il proprio flusso senza un database.
public actor InMemoryReservationsStore {
    public private(set) var agende: [Date: ReservationAgenda]
    /// Cosa è stato scritto, per chi vuole chiederlo.
    public private(set) var salvate: [(id: UUID?, customerName: String, covers: Int)] = []
    public private(set) var statiImpostati: [(id: UUID, status: ReservationStatus)] = []
    public private(set) var sedute: [UUID] = []

    /// Le durate che la superficie restituisce.
    public var durate: [ReservationStay] = []
    public func imposta(durate: [ReservationStay]) { self.durate = durate }

    public var failure: ReservationsDataFailure?

    public init(
        agende: [Date: ReservationAgenda] = [:],
        failure: ReservationsDataFailure? = nil
    ) {
        self.agende = agende
        self.failure = failure
    }

    /// Fa fallire ogni operazione successiva, per disegnare lo stato di errore.
    public func fail(with failure: ReservationsDataFailure?) { self.failure = failure }

    private func guardFailure() throws(ReservationsDataFailure) {
        if let failure { throw failure }
    }

    /// La superficie pronta da iniettare.
    public var data: any ReservationsData { Superficie(store: self) }
}

extension InMemoryReservationsStore {
    public struct Superficie: ReservationsData {
        let store: InMemoryReservationsStore

        public func agenda(day: Date) async throws(ReservationsDataFailure) -> ReservationAgenda {
            try await store.readAgenda(day: day)
        }
        public func save(
            id: UUID?, customerName: String, phone: String?, startsAt: Date,
            endsAt: Date, covers: Int, tableId: UUID?, note: String?, customerId: UUID?
        ) async throws(ReservationsDataFailure) -> UUID {
            try await store.save(id: id, customerName: customerName, covers: covers)
        }
        public func setStatus(
            id: UUID, status: ReservationStatus
        ) async throws(ReservationsDataFailure) {
            try await store.setStatus(id: id, status: status)
        }
        public func seat(
            id: UUID, waiterID: UUID?
        ) async throws(ReservationsDataFailure) -> UUID {
            try await store.seat(id: id)
        }
        public func stays() async throws(ReservationsDataFailure) -> [ReservationStay] {
            try await store.readStays()
        }
    }

    func readAgenda(day: Date) throws(ReservationsDataFailure) -> ReservationAgenda {
        try guardFailure()
        return agende[day] ?? ReservationAgenda(reservations: [], tables: [])
    }
    func save(
        id: UUID?, customerName: String, covers: Int
    ) throws(ReservationsDataFailure) -> UUID {
        try guardFailure()
        salvate.append((id, customerName, covers))
        return id ?? UUID()
    }
    func setStatus(id: UUID, status: ReservationStatus) throws(ReservationsDataFailure) {
        try guardFailure()
        statiImpostati.append((id, status))
    }
    func readStays() throws(ReservationsDataFailure) -> [ReservationStay] {
        try guardFailure()
        return durate
    }
    func seat(id: UUID) throws(ReservationsDataFailure) -> UUID {
        try guardFailure()
        sedute.append(id)
        return UUID()
    }
}
