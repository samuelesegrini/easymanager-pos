import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled), .serialized)
struct OrderRepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "sala1@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsRoomsAndTables() async throws {
        let repo = TableRepository(client: try await loggedClient())
        #expect(try await repo.rooms().map(\.name) == ["Sala", "Dehors"])
        #expect(try await repo.tableStatus().count == 6)
    }

    @Test func concurrentOpenReturnsTheSameOrder() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "2" })
        let repo = OrderRepository(client: client)

        async let first = repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)
        async let second = repo.openOrder(tableId: table.tableId, covers: 4, waiterId: nil)
        let (a, b) = try await (first, second)
        #expect(a == b)
        try await repo.closeOrder(a)
    }

    @Test func databaseSnapshotsVariantPriceAndDepartment() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "3" })
        let margherita = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = OrderRepository(client: client)
        let orderId = try await repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)

        try await repo.addLines(orderId: orderId, [
            NewOrderLine(
                menuItemId: margherita.id,
                quantity: 2,
                variants: [OrderVariant(name: "Bufala", priceDeltaCents: 250)],
                note: "ben cotta",
                course: 1
            )
        ])

        let line = try #require(try await repo.lines(orderId: orderId).first)
        #expect(line.itemName == "Margherita")
        #expect(line.unitPriceCents == margherita.priceCents + 250)
        #expect(line.department == "pizzeria")
        #expect(line.quantity == 2)
        #expect(line.variants == [OrderVariant(name: "Bufala", priceDeltaCents: 250)])
        #expect(line.note == "ben cotta")
        #expect(line.status == .inviata)
        try await repo.closeOrder(orderId)
    }

    @Test func closedOrderRejectsNewLinesAndFreesTable() async throws {
        let client = try await loggedClient()
        let tableRepo = TableRepository(client: client)
        let table = try #require(try await tableRepo.tableStatus().first { $0.name == "D1" })
        let item = try #require(try await MenuRepository(client: client).items().first)
        let repo = OrderRepository(client: client)
        let orderId = try await repo.openOrder(tableId: table.tableId, covers: 2, waiterId: nil)

        try await repo.closeOrder(orderId)
        #expect(try await tableRepo.tableStatus().first { $0.name == "D1" }?.occupied == false)
        await #expect(throws: (any Error).self) {
            try await repo.addLines(orderId: orderId, [
                NewOrderLine(menuItemId: item.id, quantity: 1)
            ])
        }
    }
}
