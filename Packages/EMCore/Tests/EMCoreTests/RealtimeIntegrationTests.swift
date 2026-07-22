import Foundation
import Testing
@testable import EMCore

let integrationEnabled = ProcessInfo.processInfo.environment["EM_IT"] == "1"

// Serializzata: `client.channel(topic)` restituisce la stessa channel per lo
// stesso topic, quindi due test sulla stessa tabella si spengono a vicenda.
@Suite(.enabled(if: integrationEnabled), .serialized)
struct RealtimeIntegrationTests {
    @Test func receivesMenuItemUpdate() async throws {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cucina@dev.local", password: "dev-password")

        let items: [MenuItem] = try await client.from("menu_items")
            .select().eq("name", value: "Caffè").execute().value
        let caffe = try #require(items.first)

        let observer = RealtimeObserver(client: client)
        let stream = try await observer.changes(table: "menu_items")

        // `changes` ritorna solo dopo la subscribe: l'update non può più
        // perdersi durante il cold start del servizio Realtime.
        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: caffe.id, p_flag: !caffe.soldOut)).execute()

        // L'attesa resta a tempo: anche dopo una subscribe riuscita, una
        // regressione nel flusso eventi non deve lasciare il test appeso.
        let received = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await change in stream {
                    if case .update = change { return true }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(20))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        #expect(received, "Nessun update ricevuto entro 20s: il servizio Realtime è pronto?")
        _ = try await client.rpc("set_sold_out",
            params: P(p_item_id: caffe.id, p_flag: caffe.soldOut)).execute()
        await observer.stop()
    }

    /// Una seconda `changes()` deve chiudere la prima, non lasciarla iscritta
    /// sul server con il suo task appeso a vita.
    @Test func resubscribingReplacesThePreviousChannel() async throws {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cucina@dev.local", password: "dev-password")

        let observer = RealtimeObserver(client: client)
        let first = try await observer.changes(table: "menu_items")
        _ = try await observer.changes(table: "menu_categories")

        // Il primo stream è terminato: iterarlo finisce subito invece di
        // restare appeso in attesa di eventi che nessuno gli manderà piu'.
        let firstFinished = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in first {}
                return true
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
        #expect(firstFinished, "il primo stream non è stato chiuso")
        await observer.stop()
    }
}
