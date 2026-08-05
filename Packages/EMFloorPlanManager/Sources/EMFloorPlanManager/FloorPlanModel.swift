import Foundation
import Observation
import EMCore

/// Lo stato osservabile della mappa della sala: sale, tavoli e sala selezionata.
///
/// Tiene l'anagrafica caricata da `TableRepository` e la filtra per
/// sala per ``FloorPlanView``. Gli errori di caricamento non sollevano: finiscono
/// in ``lastError``, così la mappa già a schermo non sparisce quando la rete cade.
@Observable
@MainActor
public final class FloorPlanModel {
    /// Le sale del locale, in ordine di visualizzazione.
    public private(set) var rooms: [Room] = []
    /// Tutti i tavoli di tutte le sale; si filtrano con ``tables(in:)``.
    public private(set) var allTables: [TableStatus] = []
    /// La sala mostrata dalla vista; l'utente la cambia col selettore.
    public var selectedRoom: Room?
    /// L'ultimo errore di caricamento da mostrare, `nil` se l'ultimo è riuscito.
    public var lastError: String?

    private var liveUpdates: RealtimeObserver?
    private var pump: Task<Void, Never>?

    /// Crea un modello vuoto; i dati arrivano con ``load(using:)`` o ``apply(rooms:tables:)``.
    public init() {}

    /// Sostituisce sale e tavoli, mantenendo valida la selezione di sala.
    ///
    /// Se la sala selezionata non esiste più (o non era impostata), passa alla
    /// prima disponibile.
    /// - Parameters:
    ///   - rooms: Le sale da mostrare.
    ///   - tables: Lo stato di tutti i tavoli.
    public func apply(rooms: [Room], tables: [TableStatus]) {
        // Le sale di banco non stanno sulla mappa: i loro "tavoli" sono gli slot
        // dove la cassa parcheggia gli scontrini, e disegnarli in sala
        // confonderebbe e basta. Si filtrano qui, in un punto solo, così nessuna
        // vista deve ricordarsene.
        //
        // Si tolgono i tavoli delle sale che **risultano** banco, non quelli
        // delle sale assenti dall'elenco: un tavolo la cui sala non è stata
        // caricata resta visibile. Sparire dalla mappa è il modo peggiore di
        // segnalare un dato incoerente — quel tavolo esiste, magari è occupato,
        // e nessuno andrebbe più a servirlo.
        let banco = Set(rooms.filter(\.isCounter).map(\.id))
        let visibili = rooms.filter { !$0.isCounter }
        self.rooms = visibili
        allTables = tables.filter { !banco.contains($0.roomId) }
        if selectedRoom == nil || !visibili.contains(where: { $0.id == selectedRoom?.id }) {
            selectedRoom = visibili.first
        }
    }

    /// Carica sale e tavoli dal repository, in parallelo.
    ///
    /// In caso di errore aggiorna ``lastError`` senza sollevare e senza svuotare
    /// i dati già presenti.
    /// - Parameter repository: L'accesso ai dati della sala (`TableRepository`).
    public func load(using repository: TableRepository) async {
        do {
            async let loadedRooms = repository.rooms()
            async let loadedTables = repository.tableStatus()
            apply(rooms: try await loadedRooms, tables: try await loadedTables)
            lastError = nil
        } catch {
            lastError = "Sala non aggiornata: \(error.localizedDescription)"
        }
    }

    /// Tiene la mappa fresca da sola: a ogni cambio di riga d'ordine ricarica.
    ///
    /// È la metà di ritorno del flusso vitale (spec §5 flusso 2): la cucina segna
    /// «pronta» e il badge deve comparire in sala **senza che il cameriere tocchi
    /// niente**. Prima questa vista si caricava una volta sola e restava ferma.
    ///
    /// - Note: una postazione è di sala **o** di cucina, mai entrambe, quindi
    ///   questo osservatore e quello del Kitchen Display non convivono nello stesso
    ///   processo (si contenderebbero la stessa channel `order_lines`).
    /// - Parameter client: Il client Supabase della postazione.
    public func startLiveUpdates(client: SupabaseClient) async {
        let repository = TableRepository(client: client)
        await load(using: repository)
        await liveUpdates?.stop()
        let observer = RealtimeObserver(client: client)
        liveUpdates = observer
        guard let stream = try? await observer.changes(table: "order_lines") else {
            // Senza realtime la sala resta utilizzabile, solo non si aggiorna da
            // sé: si dice, invece di far credere che sia tutto aggiornato.
            lastError = "Aggiornamento automatico non attivo: tira giù per ricaricare."
            return
        }
        pump = Task { [weak self] in
            for await _ in stream {
                guard let self else { return }
                await self.load(using: repository)
            }
        }
    }

    /// Ferma l'ascolto e libera la channel. Idempotente.
    public func stopLiveUpdates() async {
        pump?.cancel()
        pump = nil
        await liveUpdates?.stop()
        liveUpdates = nil
    }

    /// I tavoli di una sala.
    /// - Parameter roomId: La sala di cui filtrare i tavoli.
    /// - Returns: I `TableStatus` appartenenti a quella sala.
    public func tables(in roomId: UUID) -> [TableStatus] {
        allTables.filter { $0.roomId == roomId }
    }

    /// Quanti piatti sono pronti al passe in una sala: la somma dei badge.
    /// - Parameter roomId: La sala su cui contare.
    public func readyCount(in roomId: UUID) -> Int {
        tables(in: roomId).reduce(0) { $0 + $1.readyCount }
    }

    /// Quanti tavoli di una sala sono occupati.
    /// - Parameter roomId: La sala su cui contare.
    /// - Returns: Il numero di tavoli con un conto aperto.
    public func occupiedCount(in roomId: UUID) -> Int {
        tables(in: roomId).count(where: \.occupied)
    }
}
