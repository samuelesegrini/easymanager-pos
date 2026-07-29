import Foundation
import Testing
import EMCore
@testable import EMKitchenDisplay

let kitchenIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: kitchenIntegrationEnabled), .serialized)
@MainActor
struct KitchenBoardIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "sala1@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsDepartmentWorkAndClearsOnAdvanceToServed() async throws {
        let client = try await loggedClient()
        let table = try #require(try await TableRepository(client: client)
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await MenuRepository(client: client)
            .items().first { $0.name == "Margherita" })
        let repo = OrderRepository(client: client)
        let submitted = try await repo.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let line = try #require(submitted.first)

        let board = KitchenBoard(client: client, department: line.department)
        await board.load()
        #expect(board.lines.contains { $0.id == line.id })
        #expect(board.tickets.contains { $0.id == line.orderId })

        // Tre tap: inviata -> in preparazione -> pronta -> servita (esce dalla board).
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(board.lines.first { $0.id == line.id }?.status == .inPreparazione)
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(board.lines.first { $0.id == line.id }?.status == .pronta)
        await board.advance(try #require(board.lines.first { $0.id == line.id }))
        #expect(!board.lines.contains { $0.id == line.id })

        try await repo.closeOrder(line.orderId)
    }
}
