import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite(.enabled(if: integrationEnabled), .serialized)
struct ReservationLoyaltyIntegrationTests {
    func loggedCassa() async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        try await enterShift(client)
        return client
    }

    @Test func savesReservationAndRejectsOverlap() async throws {
        let client = try await loggedCassa()
        let repo = Reservations(client: client)
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "D1" })
        // Finestra lontana nel futuro: non urta prenotazioni lasciate da run precedenti.
        let start = Date().addingTimeInterval(60 * 60 * 24 * 30)

        let id = try await repo.save(id: nil, customerName: "Test Rossi", phone: "333",
            startsAt: start, endsAt: start.addingTimeInterval(7200), covers: 2,
            tableId: table.tableId, note: nil, customerId: nil)
        #expect(try await repo.day(start).contains { $0.id == id })

        // Stesso tavolo, finestra accavallata: il database deve rifiutare.
        await #expect(throws: (any Error).self) {
            try await repo.save(id: nil, customerName: "Test Bianchi", phone: nil,
                startsAt: start.addingTimeInterval(3600),
                endsAt: start.addingTimeInterval(10800), covers: 2,
                tableId: table.tableId, note: nil, customerId: nil)
        }

        // Il no_show libera lo slot: la stessa finestra torna prenotabile.
        try await repo.setStatus(id, .noShow)
        let reused = try await repo.save(id: nil, customerName: "Test Neri", phone: nil,
            startsAt: start, endsAt: start.addingTimeInterval(7200), covers: 2,
            tableId: table.tableId, note: nil, customerId: nil)
        try await repo.setStatus(reused, .noShow)   // pulizia per il run successivo
    }

    @Test func bookingRulesSurviveARoundTrip() async throws {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        let repo = Reservations(client: client)
        let prima = try await repo.bookingRules()

        let nuove = BookingRules(
            onlineEnabled: true, onlineMaxParty: 6, onlineMaxCovers: 20, onlineNoticeMinutes: 60,
            onlineDaysAhead: 30, slotMinutes: 15, venueName: "Prova", venuePhone: "055 1",
            venueAddress: "Via Prova 1",
            hours: [.init(weekday: 5, firstSeating: "19:30", lastSeating: "21:45")],
            durations: [.init(minCovers: 1, minutes: 90), .init(minCovers: 5, minutes: 150)],
            closedDays: ["2099-12-25"])
        try await repo.saveBookingRules(nuove)
        #expect(try await repo.bookingRules() == nuove)

        // Senza un limite suo la pagina torna a usare tutta la capienza.
        var senzaLimite = nuove
        senzaLimite.onlineMaxCovers = nil
        try await repo.saveBookingRules(senzaLimite)
        #expect(try await repo.bookingRules() == senzaLimite)

        try await repo.saveBookingRules(prima)
    }

    @Test func seatingOpensTheOrderAndMarksArrived() async throws {
        let client = try await loggedCassa()
        let repo = Reservations(client: client)
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "D2" })
        let start = Date().addingTimeInterval(600)

        // Pulizia difensiva: un run precedente interrotto può aver lasciato una
        // prenotazione viva su questo tavolo, che occuperebbe la finestra e farebbe
        // fallire il salvataggio. Il vincolo è corretto — è lo strascico da togliere.
        for stale in try await repo.day(start)
            where stale.tableId == table.tableId && stale.status.occupiesSlot {
            try await repo.setStatus(stale.id, .noShow)
        }

        let id = try await repo.save(id: nil, customerName: "Test Arrivo", phone: nil,
            startsAt: start, endsAt: start.addingTimeInterval(7200), covers: 2,
            tableId: table.tableId, note: nil, customerId: nil)
        let orderId = try await repo.seat(id, waiterId: nil)

        let seated = try #require(try await repo.day(start).first { $0.id == id })
        #expect(seated.status == .arrivata)
        #expect(seated.orderId == orderId)

        // Pulizia: chiudi il conto e libera lo slot. Senza il no_show la
        // prenotazione resta `arrivata` e continua a occupare la finestra, così il
        // run successivo urterebbe il vincolo anti-sovrapposizione (che è giusto:
        // è il test a doversi ripulire, non il vincolo ad allentarsi).
        try await Orders(client: client).cancelOrder(orderId)
        try await repo.setStatus(id, .noShow)
    }

    @Test func loyaltyLookupByCardAndRefusesOverdraft() async throws {
        let client = try await loggedCassa()
        let repo = Loyalty(client: client)
        let cliente = try #require(try await repo.byCard("TESSERA-DEV-1"))
        #expect(cliente.name == "Cliente Dev")

        // Il saldo può essere qualunque: riscattare più del dovuto deve fallire.
        await #expect(throws: (any Error).self) {
            _ = try await repo.redeem(customerId: cliente.id, points: 1_000_000)
        }

        let settings = try await repo.settings()
        #expect(settings.centsPerPoint > 0)
        #expect(settings.pointValueCents > 0)
    }

    @Test func exportsAndErasesACustomer() async throws {
        let client = try await loggedCassa()
        let repo = Loyalty(client: client)
        let card = "PRIVACY-\(UUID().uuidString)"
        let id = try await repo.createCustomer(name: "Test Privacy", contact: nil, cardCode: card)

        let exported = try await repo.exportCustomer(id: id)
        #expect(exported.contains("Test Privacy"))
        #expect(exported.contains(card))

        try await repo.eraseCustomer(id: id)
        #expect(try await repo.byCard(card) == nil)
        #expect(try await repo.byId(id) == nil)
        await #expect(throws: EMCoreError.validation(ValidationFailure(diagnosticCode: "23503"))) {
            try await repo.eraseCustomer(id: id)
        }
    }

    @Test func readsTheMinimumAppVersion() async throws {
        let client = try await loggedCassa()
        let minimum = try await StationSession(client: client).minimumAppVersion()
        #expect(minimum >= AppVersion(major: 0, minor: 7, patch: 0))
    }
}
