public import Foundation
public import Observation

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
    /// Cresce a ogni riga da cucinare comparsa dopo la prima lettura: una comanda
    /// nuova o una portata appena chiamata. La view ci aggancia il suono.
    public private(set) var arrivals = 0
    /// L'ultimo tap che si può ancora annullare; `nil` se non ce n'è.
    ///
    /// Una riga `servita` lascia la board, quindi senza questo non ci sarebbe
    /// più niente da toccare per rimediare.
    public var undoableTap: Tap? { taps.last }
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
    /// Gli ultimi tap di questa postazione, dal più vecchio.
    private var taps: [Tap] = []
    /// Le righe già annunciate, o già presenti alla prima lettura (`nil` finché
    /// non c'è stata). Restano anche dopo che la riga è uscita: riportare
    /// indietro un piatto servito per errore non è una comanda nuova.
    private var announced: Set<UUID>?

    /// Un tap andato a buon fine: la riga com'era prima, e dove è finita.
    public struct Tap: Sendable, Equatable {
        public let line: KitchenLine
        public let status: OrderLineStatus
    }

    public init(
        data: any KitchenData,
        department: String,
        thresholds: WaitThresholds = .standard
    ) {
        self.department = department
        self.thresholds = thresholds
        self.data = data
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
        // Una portata non chiamata si guarda e basta.
        guard !line.isHeld, let next = line.status.next else { return }
        do {
            try await data.advance(lineID: line.id, to: next)
            taps.append(Tap(line: line, status: next))
            if taps.count > Self.maxTaps { taps.removeFirst() }
            lastError = nil
            lastFailure = nil
        } catch {
            // Il tap non ha avuto effetto: dirlo, e NON ricaricare — così la riga
            // resta dov'era e il cuoco vede che è ancora da fare.
            lastFailure = error
            lastError = "\(line.itemName): \(String(describing: error))"
            return
        }
        await start()
    }

    private static let maxTaps = 20

    /// Annulla l'ultimo tap: la riga torna allo stato di prima.
    ///
    /// Si può ripetere, un tap alla volta. Se nel frattempo un'altra postazione ha
    /// mosso la riga, resta com'è e si dice perché.
    public func undoLastTap() async {
        guard let tap = taps.popLast() else { return }
        do {
            try await data.revert(lineID: tap.line.id, from: tap.status, to: tap.line.status)
            lastError = nil
            lastFailure = nil
        } catch {
            // Dopo un guasto di rete si deve poter riprovare; su una riga che è
            // cambiata, riprovare darebbe lo stesso no.
            if error != .lineChanged { taps.append(tap) }
            lastFailure = error
            lastError = error == .lineChanged
                ? "\(tap.line.itemName): un'altra postazione l'ha già cambiata"
                : "\(tap.line.itemName): \(String(describing: error))"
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
            lastError = String(describing: failure)
        }
    }

    private func apply(_ fresh: [KitchenLine]) {
        let toCook = Set(fresh.filter { !$0.isHeld }.map(\.id))
        // Solo dopo la prima lettura: il carico iniziale non è un "arrivo".
        if let announced { arrivals += toCook.subtracting(announced).count }
        announced = (announced ?? []).union(toCook)
        lines = fresh
    }

    /// I ticket (uno per ordine), i più vecchi prima.
    public var tickets: [KitchenTicket] { kitchenTickets(from: lines) }
    /// Il lavoro aggregato per piatto.
    public var aggregates: [KitchenAggregate] { kitchenAggregates(from: lines) }
    /// Il riepilogo a un dato istante.
    public func overview(now: Date) -> KitchenOverview { kitchenOverview(from: lines, now: now) }
}
