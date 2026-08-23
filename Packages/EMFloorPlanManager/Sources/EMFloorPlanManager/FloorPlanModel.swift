public import Foundation
public import Observation
public import EMCoreDomain

/// Lo stato osservabile della mappa della sala: sale, tavoli e sala selezionata.
///
/// Tiene l'anagrafica caricata da `Tables` e la filtra per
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
    /// L'ultimo fallimento tipizzato ricevuto dalla sorgente dati.
    public private(set) var lastFailure: FloorPlanDataFailure?
    /// `true` quando i dati visibili sono utili ma non più confermati correnti.
    public private(set) var isStale = false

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

    /// Applies the initial authoritative snapshot and then keeps consuming
    /// freshness-aware updates from the feature-owned data seam.
    public func start(using data: any FloorPlanData) async {
        stopUpdates()
        let updates = data.updates()
        await withCheckedContinuation { started in
            pump = Task { [weak self] in
                var receivedInitial = false
                for await update in updates {
                    guard let self else {
                        if !receivedInitial { started.resume() }
                        return
                    }
                    self.receive(update)
                    if !receivedInitial {
                        receivedInitial = true
                        started.resume()
                    }
                }
                if !receivedInitial {
                    self?.receive(.stale(nil, .unavailable))
                    started.resume()
                }
            }
        }
    }

    /// Stops this model's update consumption. Idempotent.
    public func stopUpdates() {
        pump?.cancel()
        pump = nil
    }

    private func receive(_ update: FloorPlanUpdate) {
        switch update {
        case .current(let snapshot):
            apply(rooms: snapshot.rooms, tables: snapshot.tables)
            isStale = false
            lastFailure = nil
            lastError = nil
        case .stale(let snapshot, let failure):
            if let snapshot {
                apply(rooms: snapshot.rooms, tables: snapshot.tables)
            }
            isStale = true
            lastFailure = failure
            lastError = failure.displayMessage
        }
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
