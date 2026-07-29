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
        self.rooms = rooms
        allTables = tables
        if selectedRoom == nil || !rooms.contains(where: { $0.id == selectedRoom?.id }) {
            selectedRoom = rooms.first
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

    /// I tavoli di una sala.
    /// - Parameter roomId: La sala di cui filtrare i tavoli.
    /// - Returns: I `TableStatus` appartenenti a quella sala.
    public func tables(in roomId: UUID) -> [TableStatus] {
        allTables.filter { $0.roomId == roomId }
    }

    /// Quanti tavoli di una sala sono occupati.
    /// - Parameter roomId: La sala su cui contare.
    /// - Returns: Il numero di tavoli con un conto aperto.
    public func occupiedCount(in roomId: UUID) -> Int {
        tables(in: roomId).count(where: \.occupied)
    }
}
