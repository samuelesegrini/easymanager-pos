import Foundation
import EMCore
import EMCoreDomain

/// Il servizio visto da chi accoglie: chi aspetta, chi arriva, chi è seduto,
/// quanto restano i tavoli e quali vanno sparecchiati (`00054`).
protocol ServizioData: Sendable {
    func lista() async throws(AdminDataFailure) -> [WaitlistEntry]
    /// Mette in lista un gruppo. Con lo stesso `id` si può ripetere.
    func aggiungi(
        id: UUID, nome: String, coperti: Int, telefono: String?, nota: String?
    ) async throws(AdminDataFailure)
    func rinuncia(id: UUID) async throws(AdminDataFailure)
    /// Apre il conto del gruppo sul tavolo. `.backend("EMOCC")` se il tavolo
    /// l'ha preso qualcun altro.
    func accomoda(id: UUID, tavolo: UUID, cameriere: UUID?) async throws(AdminDataFailure) -> UUID
    func pulito(tavolo: UUID) async throws(AdminDataFailure)

    func durate() async throws(AdminDataFailure) -> [StayEstimate]
    /// `nil` torna alla durata misurata.
    func imposta(daCoperti: Int, minuti: Int?) async throws(AdminDataFailure)

    func foglio(da: Date, a: Date) async throws(AdminDataFailure) -> [ServiceSheetRow]
    func ospiti(ordine: UUID) async throws(AdminDataFailure) -> [SeatedGuest]
}

struct EMCoreServizioData: ServizioData {
    let reservations: Reservations
    let tables: Tables

    func lista() async throws(AdminDataFailure) -> [WaitlistEntry] {
        try await admin { try await reservations.waitlist() }
    }

    func aggiungi(
        id: UUID, nome: String, coperti: Int, telefono: String?, nota: String?
    ) async throws(AdminDataFailure) {
        try await admin {
            try await reservations.joinWaitlist(
                id: id, name: nome, covers: coperti, phone: telefono, note: nota)
        }
    }

    func rinuncia(id: UUID) async throws(AdminDataFailure) {
        try await admin { try await reservations.leaveWaitlist(id: id) }
    }

    func accomoda(id: UUID, tavolo: UUID, cameriere: UUID?) async throws(AdminDataFailure) -> UUID {
        try await admin {
            try await reservations.seatWaitlist(id: id, tableId: tavolo, waiterId: cameriere)
        }
    }

    func pulito(tavolo: UUID) async throws(AdminDataFailure) {
        try await admin { try await tables.markClean(tableId: tavolo) }
    }

    func durate() async throws(AdminDataFailure) -> [StayEstimate] {
        try await admin { try await reservations.stays() }
    }

    func imposta(daCoperti: Int, minuti: Int?) async throws(AdminDataFailure) {
        try await admin { try await reservations.setStay(minCovers: daCoperti, minutes: minuti) }
    }

    func foglio(da: Date, a: Date) async throws(AdminDataFailure) -> [ServiceSheetRow] {
        try await admin { try await reservations.serviceSheet(from: da, to: a) }
    }

    func ospiti(ordine: UUID) async throws(AdminDataFailure) -> [SeatedGuest] {
        try await admin { try await reservations.guests(orderId: ordine) }
    }
}
