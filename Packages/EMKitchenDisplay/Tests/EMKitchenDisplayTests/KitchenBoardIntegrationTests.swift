import Foundation
import Testing
import EMCoreDomain
import EMCore
@testable import EMKitchenDisplay

let kitchenIntegrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: kitchenIntegrationEnabled), .serialized)
@MainActor
struct KitchenBoardIntegrationTests {
    func loggedClient() async throws -> EMCoreClient {
        let environment = ProcessInfo.processInfo.environment
        let endpoint = try #require(URL(
            string: environment["EM_SUPABASE_URL"] ?? "http://127.0.0.1:54321"
        ))
        let publicKey = environment["EM_SUPABASE_ANON_KEY"]
            ?? "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM4MTI5OTZ9.CRXP1A7WOeoJeXxjNni43kdQwgnWNReilDMblYTn_I0"
        let client = try EMCoreClient.live(configuration: EMCoreConfiguration(
            endpoint: endpoint,
            publicKey: publicKey,
            sessionPersistence: .memory
        ))
        _ = try await client.station.configure(StationCredentials(
            email: "sala1@dev.local",
            password: "dev-password"
        ))
        return client
    }

    @Test func loadsDepartmentWorkAndClearsOnAdvanceToServed() async throws {
        let client = try await loggedClient()
        let table = try #require(try await client.tables
            .tableStatus().first { $0.name == "D2" })
        let item = try #require(try await client.menu
            .items().first { $0.name == "Margherita" })
        let repo = client.orders
        let submitted = try await repo.submitOrder(
            submissionId: UUID(), tableId: table.tableId, covers: 2, waiterId: nil,
            lines: [NewOrderLine(menuItemId: item.id, quantity: 1)])
        let line = try #require(submitted.first)

        let board = KitchenBoard(
            data: EMCoreKitchenData(kitchen: client.kitchen),
            department: line.department
        )
        await board.start()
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
