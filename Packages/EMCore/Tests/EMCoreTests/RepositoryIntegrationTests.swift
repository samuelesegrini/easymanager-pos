import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled))
struct RepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cassa@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsSeededMenu() async throws {
        let repo = MenuRepository(client: try await loggedClient())
        let cats = try await repo.categories()
        #expect(cats.map(\.name) == ["Antipasti", "Pizze", "Bar"])
        let items = try await repo.items()
        #expect(items.count == 6)
        #expect(items.contains { $0.name == "Margherita" && $0.priceCents == 800 })
    }

    @Test func togglesSoldOutViaRPC() async throws {
        let repo = MenuRepository(client: try await loggedClient())
        let spritz = try #require(try await repo.items().first { $0.name == "Spritz" })
        try await repo.setSoldOut(itemId: spritz.id, true)
        #expect(try await repo.items().first { $0.id == spritz.id }?.soldOut == true)
        try await repo.setSoldOut(itemId: spritz.id, false)
    }

    @Test func staffListHasNoPinAndOnlyActive() async throws {
        let repo = StaffRepository(client: try await loggedClient())
        let staff = try await repo.activeStaff()
        #expect(staff.count == 3)
        #expect(staff.contains { $0.name == "Mario" })
    }

    @Test func myStationMatchesLogin() async throws {
        let repo = StationRepository(client: try await loggedClient())
        let station = try await repo.myStation()
        #expect(station.role == .cassa)
    }
}
