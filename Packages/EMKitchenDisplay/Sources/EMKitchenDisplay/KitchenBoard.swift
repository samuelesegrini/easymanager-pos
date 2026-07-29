import Foundation
import Observation
import EMCore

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

    public let department: String
    public let thresholds: WaitThresholds

    private let repo: OrderRepository
    private let observer: RealtimeObserver
    private var pump: Task<Void, Never>?

    public init(client: SupabaseClient, department: String,
                thresholds: WaitThresholds = .standard) {
        self.department = department
        self.thresholds = thresholds
        self.repo = OrderRepository(client: client)
        self.observer = RealtimeObserver(client: client)
    }

    /// Prima lettura (o refresh manuale).
    public func load() async {
        isLoading = true
        defer { isLoading = false }
        if let fresh = try? await repo.activeKitchenLines(department: department) {
            apply(fresh)
        }
    }

    /// Carica e poi ascolta Realtime: a ogni cambio riga ricarica il reparto.
    /// Il `Task` creato qui eredita l'isolamento `@MainActor`, quindi `apply` è
    /// sempre sul main actor.
    public func start() async {
        await load()
        guard let stream = try? await observer.changes(table: "order_lines") else { return }
        pump = Task { [weak self] in
            for await _ in stream {
                guard let self else { return }
                if let fresh = try? await self.repo.activeKitchenLines(department: self.department) {
                    self.apply(fresh)
                }
            }
        }
    }

    /// Ferma l'ascolto e libera il canale. Idempotente.
    public func stop() async {
        pump?.cancel()
        pump = nil
        await observer.stop()
    }

    /// Un tap al passe: porta la riga allo stato successivo e ricarica. `servita`
    /// la toglie dalla board.
    public func advance(_ line: KitchenLine) async {
        guard let next = line.status.next else { return }
        try? await repo.advanceLine(line.id, to: next)
        if let fresh = try? await repo.activeKitchenLines(department: department) {
            apply(fresh)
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
