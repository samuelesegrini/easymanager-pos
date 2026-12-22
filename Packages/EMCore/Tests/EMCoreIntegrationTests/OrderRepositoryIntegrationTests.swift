import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite(.enabled(if: integrationEnabled), .serialized)
struct OrderRepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = makeTestVendorClient()
        _ = try await client.auth.signIn(email: "sala1@dev.local", password: "dev-password")
        // I test si ripuliscono annullando il conto, e per quello serve un turno.
        try await enterShift(client)
        return client
    }

    @Test func loadsRoomsAndTables() async throws {
        let repo = Tables(client: try await loggedClient())
        #expect(try await repo.rooms().map(\.name) == ["Sala", "Dehors"])
        #expect(try await repo.tableStatus().count == 6)
    }

    @Test func concurrentOpenReturnsTheSameOrder() async throws {
        let client = try await loggedClient()
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "2" })
        let repo = Orders(client: client)

        async let first = repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        async let second = repo.openOrder(tableId: table.tableId, covers: 4, waiterId: nil)
        let (a, b) = try await (first, second)

        var cleanupError: (any Error)?
        for orderID in Set([a, b]) {
            do {
                try await repo.cancelOrder(orderID)
            } catch {
                cleanupError = cleanupError ?? error
            }
        }
        #expect(a == b)
        if let cleanupError {
            throw cleanupError
        }
    }

    @Test func submissionReturnsAuthoritativeRowsAndRetryIsIdempotent() async throws {
        let client = try await loggedClient()
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "3" })
        let margherita = try #require(try await MenuCatalog(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = Orders(client: client)
        let submissionID = UUID()
        let input = [
            NewOrderLine(
                menuItemId: margherita.id,
                quantity: 2,
                variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)],
                note: "ben cotta",
                course: 1
            )
        ]

        let first = try await repo.submitOrder(
            submissionId: submissionID, tableId: table.tableId, covers: 2,
            waiterId: nil, lines: input
        )
        let retry = try await repo.submitOrder(
            submissionId: submissionID, tableId: table.tableId, covers: 2,
            waiterId: nil, lines: input
        )

        let line = try #require(first.first)
        #expect(retry == first)
        #expect(try await repo.lines(orderId: line.orderId).count == 1)
        #expect(line.itemName == "Margherita")
        #expect(line.unitPriceCents == margherita.priceCents + 250)
        #expect(line.department == "pizzeria")
        #expect(line.quantity == 2)
        #expect(line.variants == [OrderVariant(name: "Bufala", priceDeltaCents: 250)])
        #expect(line.note == "ben cotta")
        #expect(line.status == .inviata)
        try await repo.cancelOrder(line.orderId)
    }

    @Test func failedLineRollsBackOrderSubmissionAndEarlierLines() async throws {
        let client = try await loggedClient()
        let tableRepo = Tables(client: client)
        let table = try #require(try await tableRepo.tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuCatalog(client: client).items().first)
        let repo = Orders(client: client)
        let submissionID = UUID()

        await #expect(throws: (any Error).self) {
            try await repo.submitOrder(
                submissionId: submissionID, tableId: table.tableId, covers: 2,
                waiterId: nil,
                lines: [
                    NewOrderLine(menuItemId: item.id, quantity: 1),
                    NewOrderLine(menuItemId: UUID(), quantity: 1),
                ]
            )
        }
        #expect(try await tableRepo.tableStatus().first { $0.name == "D1" }?.occupied == false)

        let retry = try await repo.submitOrder(
            submissionId: submissionID, tableId: table.tableId, covers: 2,
            waiterId: nil, lines: [NewOrderLine(menuItemId: item.id, quantity: 1)]
        )
        let line = try #require(retry.first)
        #expect(retry.count == 1)
        try await repo.cancelOrder(line.orderId)
        #expect(try await tableRepo.tableStatus().first { $0.name == "D1" }?.occupied == false)
    }

    @Test func kitchenLinesShowDepartmentWorkAndClearWhenServed() async throws {
        let client = try await loggedClient()
        let table = try #require(try await Tables(client: client)
            .tableStatus().first { $0.name == "4" })
        let margherita = try #require(try await MenuCatalog(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = Orders(client: client)
        // Leggere e muovere le righe è lavoro di cucina, e ha il suo modulo:
        // `Orders` sa aprire e inviare, non sa cosa succede al passe.
        let kitchen = Kitchen(client: client)

        let submitted = try await repo.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: margherita.id, quantity: 1)])
        let line = try #require(submitted.first)

        let active = try await kitchen.activeLines(department: line.department)
        let mine = try #require(active.first { $0.id == line.id })
        #expect(mine.itemName == "Margherita")
        #expect(mine.tableName == "4")
        #expect(mine.channel == .sala)
        #expect(mine.status == .inviata)

        try await kitchen.advance(line.id, to: .inPreparazione)
        let cooking = try await kitchen.activeLines(department: line.department)
        #expect(cooking.first { $0.id == line.id }?.status == .inPreparazione)

        try await kitchen.advance(line.id, to: .servita)
        let served = try await kitchen.activeLines(department: line.department)
        #expect(served.first { $0.id == line.id } == nil)

        try await repo.cancelOrder(line.orderId)
    }
}
