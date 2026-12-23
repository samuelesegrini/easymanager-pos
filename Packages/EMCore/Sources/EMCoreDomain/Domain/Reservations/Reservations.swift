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
    func capacity() async throws(EMCoreError) -> Int?
    func setCapacity(_ maxCovers: Int?) async throws(EMCoreError)
    func stays() async throws(EMCoreError) -> [StayEstimate]
    func setStay(minCovers: Int, minutes: Int?) async throws(EMCoreError)
    func waitlist() async throws(EMCoreError) -> [WaitlistEntry]
    func joinWaitlist(
        id: UUID, name: String, covers: Int, phone: String?, note: String?
    ) async throws(EMCoreError)
    func leaveWaitlist(id: UUID) async throws(EMCoreError)
    func seatWaitlist(id: UUID, tableId: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID
    func serviceSheet(from: Date, to: Date) async throws(EMCoreError) -> [ServiceSheetRow]
    func guests(orderId: UUID) async throws(EMCoreError) -> [SeatedGuest]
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

    /// I coperti che la sala regge insieme; `nil` = nessun limite.
    ///
    /// Dalla migrazione `00037` `save_reservation` rifiuta con `EMCAP` una
    /// prenotazione che lo supererebbe. Le prenotazioni dei portali entrano lo
    /// stesso: il portale le ha già confermate al cliente.
    public func capacity() async throws(EMCoreError) -> Int? {
        try await backend.capacity()
    }

    /// Imposta la capienza (solo admin); `nil` la toglie.
    public func setCapacity(_ maxCovers: Int?) async throws(EMCoreError) {
        try await backend.setCapacity(maxCovers)
    }

    /// Quanto resta un gruppo: una riga per fascia, più quelle delle sale che
    /// hanno abbastanza conti da averne una loro.
    public func stays() async throws(EMCoreError) -> [StayEstimate] {
        try await backend.stays()
    }

    /// Scrive la durata di una fascia (solo admin); `nil` torna a quella misurata.
    public func setStay(minCovers: Int, minutes: Int?) async throws(EMCoreError) {
        try await backend.setStay(minCovers: minCovers, minutes: minutes)
    }

    /// Chi aspetta un tavolo, in ordine d'arrivo.
    public func waitlist() async throws(EMCoreError) -> [WaitlistEntry] {
        try await backend.waitlist()
    }

    /// Mette in lista un gruppo. Con lo stesso `id` si può ripetere senza
    /// metterlo in coda due volte.
    public func joinWaitlist(
        id: UUID, name: String, covers: Int, phone: String?, note: String?
    ) async throws(EMCoreError) {
        try await backend.joinWaitlist(id: id, name: name, covers: covers, phone: phone, note: note)
    }

    public func leaveWaitlist(id: UUID) async throws(EMCoreError) {
        try await backend.leaveWaitlist(id: id)
    }

    /// Fa sedere un gruppo e ne apre il conto. Rifiuta con `EMOCC` se il tavolo
    /// nel frattempo è stato preso.
    public func seatWaitlist(id: UUID, tableId: UUID, waiterId: UUID?) async throws(EMCoreError) -> UUID {
        try await backend.seatWaitlist(id: id, tableId: tableId, waiterId: waiterId)
    }

    /// Le prenotazioni attive fra due istanti con allergie, etichette e visite.
    public func serviceSheet(from: Date, to: Date) async throws(EMCoreError) -> [ServiceSheetRow] {
        try await backend.serviceSheet(from: from, to: to)
    }

    /// Chi è seduto a un conto: più di uno se due prenotazioni si sono unite.
    public func guests(orderId: UUID) async throws(EMCoreError) -> [SeatedGuest] {
        try await backend.guests(orderId: orderId)
    }
}
