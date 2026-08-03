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

        struct P: Encodable { let p_item_id: UUID; let p_flag: Bool }

        // Il ripristino non può stare solo in fondo. Questo test alterna
        // l'esaurito di un piatto del seed fino a cinque volte: se fallisce o
        // viene interrotto a metà lo lascia esaurito, e a pagarlo è l'harness
        // delle Edge Functions — che importa proprio quel piatto — molto dopo
        // e lontano dalla causa. `defer` copre anche l'uscita per errore.
        defer {
            let ripristino = Task.detached {
                _ = try? await client.rpc("set_sold_out",
                    params: P(p_item_id: caffe.id, p_flag: caffe.soldOut)).execute()
            }
            _ = ripristino
        }

        // Una `subscribe` riuscita non garantisce che il server stia già
        // trasmettendo i cambi della tabella: dopo un `db reset` il servizio
        // Realtime impiega qualche secondo ad agganciare la publication, e in
        // quella finestra il primo update si perde per strada. Invece di
        // allungare l'attesa — che nasconderebbe una rottura vera dietro un
        // test lento — si ritenta l'update qualche volta: se il flusso non
        // parte mai, il test fallisce comunque.
        // Lo stream si consuma UNA volta sola: il consumatore è un task solo,
        // che vive per tutto il tentativo. Gli update si ripetono da fuori.
        let consumatore = Task {
            for await change in stream {
                if case .update = change { return true }
            }
            return false
        }

        var received = false
        var flag = !caffe.soldOut
        for _ in 1...5 where !received {
            _ = try await client.rpc("set_sold_out",
                params: P(p_item_id: caffe.id, p_flag: flag)).execute()
            flag.toggle()

            received = await withTaskGroup(of: Bool.self) { group in
                group.addTask { await consumatore.value }
                group.addTask {
                    try? await Task.sleep(for: .seconds(4))
                    return false
                }
                let first = await group.next() ?? false
                group.cancelAll()
                return first
            }
        }
        consumatore.cancel()
        #expect(received,
                "Nessun update ricevuto in 5 tentativi da 4s: il flusso Realtime non parte.")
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
