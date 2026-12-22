internal import EMCoreDomain
internal import Foundation
import Supabase

/// Un cambiamento riga ricevuto da Realtime per la tabella osservata.
/// Chi consuma decodifica il JSONObject nel proprio modello.
enum TableChange: Sendable {
    /// Riga inserita; il payload è il nuovo record.
    case insert(JSONObject)
    /// Riga aggiornata; il payload è il record dopo la modifica.
    case update(JSONObject)
    /// Riga cancellata.
    case delete
    /// Il server ha appena agganciato la tabella: la prima volta, e ogni volta
    /// che la rete torna. Quello che è cambiato prima non arriverà mai come
    /// evento, quindi chi osserva deve rileggere.
    case resumed
}

/// Wrapper minimo su Realtime v2: una subscription per tabella, eventi come
/// AsyncStream. Chi consuma decodifica il JSONObject nel proprio modello.
///
/// Un'istanza segue una singola tabella alla volta (una `channel` per
/// `RealtimeObserver`); per osservarne più di una in parallelo si creano più
/// istanze, **una per tabella**: `client.channel(topic)` restituisce la stessa
/// channel a chi chiede lo stesso topic, quindi due observer sulla stessa
/// tabella se la contendono e lo `stop()` di uno spegne anche l'altro.
/// `changes` ritorna solo a iscrizione completata e propaga gli errori
/// di subscribe al chiamante.
actor RealtimeObserver {
    private let client: SupabaseClient
    private var channel: RealtimeChannelV2?
    private var listenTask: Task<Void, Never>?
    private var resumeSubscription: RealtimeSubscription?

    /// Crea un observer sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Si iscrive ai cambiamenti di una tabella e li consegna come flusso.
    ///
    /// Chiude l'eventuale iscrizione precedente (una sola channel per istanza) e
    /// ritorna solo a iscrizione completata. Ogni evento è un ``TableChange`` con
    /// il record grezzo, che il chiamante decodifica nel proprio modello.
    /// - Parameter table: Il nome della tabella da osservare.
    /// - Returns: Un `AsyncStream` di ``TableChange`` che termina allo ``stop()``.
    /// - Throws: L'errore di `subscribe` se l'iscrizione non va a buon fine.
    func changes(table: String) async throws(EMCoreError) -> AsyncStream<TableChange> {
        // Il cold start del servizio Realtime può pesare: qui si misura, per
        // tabella (più istanze si iscrivono in parallelo, da qui l'id fresco).
        let subscribing = signposter.beginInterval("realtime subscribe",
                                                   id: signposter.makeSignpostID(),
                                                   "table \(table)")
        defer { signposter.endInterval("realtime subscribe", subscribing) }

        // Una sola channel per istanza: senza questo, una seconda chiamata
        // lascerebbe la precedente iscritta sul server e il suo task appeso.
        await stop()

        let channel = client.channel("emcore:\(table):\(UUID().uuidString)")
        self.channel = channel

        // Il filtro va registrato prima di subscribeWithError(): dopo la
        // subscribe, onPostgresChange/postgresChange emette solo un avviso e
        // non aggiunge il filtro (vedi RealtimeChannelV2._onPostgresChange).
        let actions = channel.postgresChange(AnyAction.self, schema: "public", table: table)
        let (stream, continuation) = AsyncStream.makeStream(of: TableChange.self)
        // Dopo una caduta la libreria si reiscrive da sola e lo stream non
        // finisce: senza questo, una comanda battuta mentre il Wi-Fi della cucina
        // era giù resterebbe invisibile fino al cambiamento successivo.
        resumeSubscription = channel.onSystem { message in
            if message.status == .ok { continuation.yield(.resumed) }
        }

        do {
            try await channel.subscribeWithError()
        } catch {
            logger.error("realtime subscribe fallito tabella=\(table, privacy: .public): \(String(describing: error), privacy: .public)")
            continuation.finish()
            resumeSubscription = nil
            await client.removeChannel(channel)
            self.channel = nil
            guard !Task.isCancelled else { throw .cancelled(.notSent) }
            // Se il socket cade durante l'iscrizione la libreria annulla il
            // tentativo, e quel `CancellationError` non viene da chi ascolta.
            // Qualunque sia la causa si riprova: preso per una rinuncia, lo
            // schermo della cucina restava fermo finché nessuno lo riapriva.
            throw .connectivity(ConnectivityFailure(
                disposition: .notSent, diagnosticCode: "observation-subscribe"))
        }
        logger.debug("realtime iscritto tabella=\(table, privacy: .public)")

        listenTask = Task {
            for await action in actions {
                switch action {
                case .insert(let a): continuation.yield(.insert(a.record))
                case .update(let a): continuation.yield(.update(a.record))
                case .delete: continuation.yield(.delete)
                }
            }
            continuation.finish()
        }

        return stream
    }

    /// Ferma l'ascolto e rimuove il canale Realtime. Idempotente.
    func stop() async {
        listenTask?.cancel()
        await listenTask?.value
        listenTask = nil
        resumeSubscription = nil

        if let channel {
            await client.removeChannel(channel)
        }
        channel = nil
    }
}
