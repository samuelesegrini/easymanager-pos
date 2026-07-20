import Foundation
import Testing
@testable import EMCore

let integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

@Suite(.enabled(if: integrationEnabled))
struct RealtimeIntegrationTests {
    @Test func receivesMenuItemUpdate() async throws {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cucina@dev.local", password: "dev-password")

        let items: [MenuItem] = try await client.from("menu_items")
            .select().eq("name", value: "Caffè").execute().value
        let caffe = try #require(items.first)

        let observer = RealtimeObserver(client: client)
        let stream = await observer.changes(table: "menu_items")

        // Genera un update dopo l'iscrizione.
        Task {
            try? await Task.sleep(for: .seconds(1))
            struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
            _ = try? await client.rpc("set_sold_out",
                params: P(p_item_id: caffe.id, p_flag: !caffe.soldOut)).execute()
        }

        var received = false
        for await change in stream {
            if case .update = change { received = true; break }
        }
        #expect(received)
        await observer.stop()
    }
}
