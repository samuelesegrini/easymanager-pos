public import Foundation
public import Observation
public import EMCore

/// Il modello del Kitchen Display di un reparto: carica le righe vive, resta in
/// ascolto su Realtime e le tiene fresche, avanza lo stato con un tap.
///
/// A ogni cambiamento su `order_lines` ricarica l'intera lista del reparto: il set
/// di un reparto è piccolo e la query è indicizzata su `(department, status)`,
/// quindi non vale la pena applicare i delta a mano (e sbagliarli).
@MainActor
@Observable
public final class KitchenBoard {
    /// Le righe vive del reparto, dalla più vecchia.
    public private(set) var lines: [KitchenLine] = []
    /// `true` durante una lettura.
    public private(set) var isLoading = false
    /// Cresce a ogni nuova riga comparsa dopo la prima lettura: la view ci
    /// aggancia il suono di "nuova comanda".
    public private(set) var arrivals = 0
    /// L'ultimo errore da mostrare al passe, `nil` se l'ultima operazione è andata.
    ///
    /// Al passe si tocca «pronta» e ci si volta subito: un fallimento muto farebbe
    /// credere che il piatto sia stato segnato quando non lo è (spec §10, mai
    /// fallire in silenzio). Gli altri modelli dell'app hanno già questo canale.
    public private(set) var lastError: String?
    /// Stable failure for host diagnostics and repair presentation.
    public private(set) var lastFailure: KitchenDataFailure?
    /// `true` when the visible tickets are retained from a stale snapshot.
    public private(set) var isStale = false

    public let department: String
    public let thresholds: WaitThresholds

    private let data: any KitchenData
    private var pump: Task<Void, Never>?

    public init(
        data: any KitchenData,
        department: String,
        thresholds: WaitThresholds = .standard
    ) {
        self.department = department
        self.thresholds = thresholds
        self.data = data
    }

    /// Convenience composition using the library's live client.
    public convenience init(
        client: EMCoreClient,
        department: String,
        thresholds: WaitThresholds = .standard
    ) {
        self.init(data: client.kitchen, department: department, thresholds: thresholds)
    }

    /// Prima lettura (o refresh manuale).
    ///
    /// Se la lettura fallisce si tiene la board attuale invece di svuotarla: un
    /// errore di rete non deve far sparire le comande da preparare. L'errore però
    /// si vede.
    public func start() async {
        stop()
        isLoading = true
        defer { isLoading = false }
        let updates = data.updates(department: department)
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

    /// Stops update consumption. Stream termination releases the live channel.
    public func stop() {
        pump?.cancel()
        pump = nil
    }

    /// Un tap al passe: porta la riga allo stato successivo e ricarica. `servita`
    /// la toglie dalla board.
    public func advance(_ line: KitchenLine) async {
        guard let next = line.status.next else { return }
        do {
            try await data.advance(lineID: line.id, to: next)
            lastError = nil
            lastFailure = nil
        } catch {
            // Il tap non ha avuto effetto: dirlo, e NON ricaricare — così la riga
            // resta dov'era e il cuoco vede che è ancora da fare.
            lastFailure = error
            lastError = "«\(line.itemName)» non aggiornato: \(error.displayMessage)"
            return
        }
        await start()
    }

    /// Toglie il messaggio d'errore (l'operatore l'ha letto).
    public func dismissError() { lastError = nil }

    private func receive(_ update: KitchenUpdate) {
        switch update {
        case .current(let snapshot):
            apply(snapshot.lines)
            isStale = false
            lastFailure = nil
            lastError = nil
        case .stale(let snapshot, let failure):
            if let snapshot { apply(snapshot.lines) }
            isStale = true
            lastFailure = failure
            lastError = failure.displayMessage
        }
    }

    private func apply(_ fresh: [KitchenLine]) {
        let known = Set(lines.map(\.id))
        let newOnes = fresh.filter { !known.contains($0.id) }
        // Solo dopo la prima lettura: il carico iniziale non è un "arrivo".
        if !lines.isEmpty, !newOnes.isEmpty { arrivals += newOnes.count }
        lines = fresh
    }

    /// I ticket (uno per ordine), i più vecchi prima.
    public var tickets: [KitchenTicket] { kitchenTickets(from: lines) }
    /// Il lavoro aggregato per piatto.
    public var aggregates: [KitchenAggregate] { kitchenAggregates(from: lines) }
    /// Il riepilogo a un dato istante.
    public func overview(now: Date) -> KitchenOverview { kitchenOverview(from: lines, now: now) }
}
