import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// Lista d'attesa, durate e scheda del cliente contro il database vero: qui si
/// prova il formato di quello che viaggia, le regole stanno in
/// `scripts/check_servizio_db.sh`.
@Suite(.enabled(if: integrationEnabled), .serialized)
struct ServiceIntegrationTests {
    private func logged(_ role: String) async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "\(role)@dev.local", password: "dev-password")
        try await enterShift(client)
        return client
    }

    @Test func aPartyWaitsIsSeatedAndLeavesADirtyTable() async throws {
        let client = try await logged("cassa")
        let service = Reservations(client: client)
        let tables = Tables(client: client)
        let id = UUID()
        try await service.joinWaitlist(id: id, name: "Test Attesa", covers: 2, phone: nil, note: "passeggino")
        // La risposta persa si rimanda: resta una riga sola.
        try await service.joinWaitlist(id: id, name: "Test Attesa", covers: 2, phone: nil, note: nil)

        let entry = try #require(try await service.waitlist().first { $0.id == id })
        #expect(entry.note == "passeggino")
        let table = try #require(try await tables.tableStatus().first { !$0.occupied && !$0.isCounter })
        let order = try await service.seatWaitlist(id: id, tableId: table.tableId, waiterId: nil)
        #expect(try await service.seatWaitlist(id: id, tableId: table.tableId, waiterId: nil) == order)
        #expect(try await !service.waitlist().contains { $0.id == id })

        // Il tavolo è già di questo gruppo: un altro non ci si siede.
        let other = UUID()
        try await service.joinWaitlist(id: other, name: "Test Altro", covers: 2, phone: nil, note: nil)
        await #expect {
            _ = try await service.seatWaitlist(id: other, tableId: table.tableId, waiterId: nil)
        } throws: { error in
            guard case .backend(let detail)? = error as? EMCoreError else { return false }
            return detail.diagnosticCode == "EMOCC"
        }
        try await service.leaveWaitlist(id: other)
        try await Orders(client: client).cancelOrder(order)
        try await tables.markClean(tableId: table.tableId)
        #expect(try await tables.tableStatus().first { $0.tableId == table.tableId }?.cleaningSince == nil)
    }

    @Test func aWrittenStayWinsAndGoesAway() async throws {
        let service = Reservations(client: try await logged("admin"))
        try await service.setStay(minCovers: 7, minutes: 165)
        let written = try #require(try await service.stays().first { $0.minCovers == 7 && $0.roomId == nil })
        #expect(written.minutes == 165 && written.manual)
        try await service.setStay(minCovers: 7, minutes: nil)
        #expect(try await service.stays().first { $0.minCovers == 7 && $0.roomId == nil }?.manual == false)
    }

    @Test func theCardFollowsTheGuestToTheTable() async throws {
        let client = try await logged("cassa")
        let loyalty = Loyalty(client: client)
        let service = Reservations(client: client)
        let customer = try await loyalty.createCustomer(name: "Test Scheda", contact: nil, cardCode: nil)
        await #expect(throws: EMCoreError.self) {
            try await loyalty.saveProfile(customerId: customer, note: "", tags: [], allergies: "noci", consent: false)
        }
        try await loyalty.saveProfile(
            customerId: customer, note: "finestra", tags: ["abituale"], allergies: "noci", consent: true)
        let card = try #require(try await loyalty.card(customerId: customer))
        #expect(card.allergies == "noci" && card.allergiesConsentAt != nil && card.tags == ["abituale"])
        #expect(card.visits == 0 && card.lastVisit == nil && card.favourites.isEmpty)

        let table = try #require(try await Tables(client: client).tableStatus().first {
            !$0.occupied && !$0.isCounter && $0.reservedAt == nil
        })
        let start = Date().addingTimeInterval(60)
        let reservation = try await service.save(
            id: nil, customerName: "Test Scheda", phone: nil, startsAt: start,
            endsAt: start.addingTimeInterval(3600), covers: 2, tableId: table.tableId,
            note: "torta", customerId: customer)
        let row = try #require(try await service.serviceSheet(
            from: start.addingTimeInterval(-60), to: start.addingTimeInterval(60)
        ).first { $0.id == reservation })
        #expect(row.allergies == "noci" && row.note == "torta" && row.tableName == table.name)

        let order = try await service.seat(reservation, waiterId: nil)
        let guest = try #require(try await service.guests(orderId: order).first)
        #expect(guest.customerId == customer && guest.profileNote == "finestra")

        try await Orders(client: client).cancelOrder(order)
        try await service.setStatus(reservation, .noShow)
        try await loyalty.eraseCustomer(id: customer)
        #expect(try await loyalty.card(customerId: customer) == nil)
    }
}
