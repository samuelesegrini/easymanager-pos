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

        // Il ripristino non può stare solo in fondo. Questo test alterna
        // l'esaurito di un piatto del seed fino a cinque volte: se fallisce o
        // viene interrotto a metà lo lascia esaurito, e a pagarlo è l'harness
        // delle Edge Functions — che importa proprio quel piatto — molto dopo
        // e lontano dalla causa. `defer` copre anche l'uscita per errore.
        defer {
            let ripristino = Task.detached {
                _ = try? await client.rpc("set_sold_out",
                    params: RPCParams.postgres([
                        "item_id": caffe.id,
                        "flag": caffe.soldOut,
                    ])).execute()
            }
            _ = ripristino
        }

        // Una `subscribe` riuscita non garantisce che il server stia già
        // trasmettendo i cambi della tabella: dopo un `db reset` il servizio
        // Realtime impiega qualche secondo ad agganciare la publication, e in
        // quella finestra i primi update si perdono per strada. Si insiste
        // finché non ne arriva uno, con una scadenza complessiva: un flusso
        // rotto davvero fallisce comunque, solo un po' più tardi.
        //
        // **Ogni attesa qui dentro dev'essere cancellabile.** La versione
        // precedente metteva `await consumatore.value` in gara con un timeout:
        // `Task.value` NON risponde alla cancellazione (verificato) e
        // `withTaskGroup` non torna finché ogni figlio non ha finito, quindi
        // quando Realtime non consegnava il gruppo restava appeso per sempre.
        // Non era un flake di timing: era un blocco, e si portava dietro
        // l'intero `verify.sh`. Iterare lo stream e dormire rispondono
        // entrambi alla cancellazione; attendere il valore di un task no.
        let received = await withTaskGroup(of: Bool.self) { group in
            // Un solo consumatore: lo stream si consuma una volta sola.
            group.addTask {
                for await change in stream {
                    if case .update = change { return true }
                }
                return false
            }
            // Chi provoca gli update, finché il consumatore non vince.
            group.addTask {
                var flag = !caffe.soldOut
                for _ in 1...15 {
                    _ = try? await client.rpc("set_sold_out",
                        params: RPCParams.postgres([
                            "item_id": caffe.id,
                            "flag": flag,
                        ])).execute()
                    flag.toggle()
                    try? await Task.sleep(for: .seconds(2))
                }
                return false
            }
            let primo = await group.next() ?? false
            group.cancelAll()
            return primo
        }
        #expect(received,
                "Nessun update ricevuto in 30s: il flusso Realtime non parte.")
        _ = try await client.rpc("set_sold_out",
            params: RPCParams.postgres([
                "item_id": caffe.id,
                "flag": caffe.soldOut,
            ])).execute()
        await observer.stop()
    }

    /// `stop()` deve tornare, sempre.
    ///
    /// Il task di ascolto è fermo dentro `for await` sullo stream della
    /// libreria: cancellarlo e poi attenderne il valore **mentre la channel è
    /// ancora iscritta** significa aspettare uno stream che non ha motivo di
    /// finire. È così che la suite si incastrava a metà — processo vivo, nessun
    /// avanzamento — e con lei ogni `verify.sh` completo.
    @Test func stopReturnsEvenWithALiveStream() async throws {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "cucina@dev.local", password: "dev-password")

        let observer = RealtimeObserver(client: client)
        _ = try await observer.changes(table: "menu_items")

        let tornato = await withTaskGroup(of: Bool.self) { group in
            group.addTask { await observer.stop(); return true }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        #expect(tornato, "stop() non è tornato entro 10s: il task di ascolto resta appeso")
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
