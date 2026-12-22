public import Foundation

/// La barra di riepilogo sempre visibile — la correzione della lamentela n.1 sui
/// KDS concorrenti (spec §12): quanti ticket aperti, l'attesa del più vecchio, il
/// conteggio per stato. Non si perde mai il polso del passe scorrendo.
public struct KitchenOverview: Sendable, Equatable {
    public let ticketCount: Int
    public let oldestWaitSeconds: TimeInterval
    public let inviate: Int
    public let inPreparazione: Int
    public let pronte: Int
    /// Le righe di portate che la sala non ha ancora chiamato.
    public let inAttesa: Int

    public init(ticketCount: Int, oldestWaitSeconds: TimeInterval,
                inviate: Int, inPreparazione: Int, pronte: Int, inAttesa: Int = 0) {
        self.ticketCount = ticketCount
        self.oldestWaitSeconds = oldestWaitSeconds
        self.inviate = inviate
        self.inPreparazione = inPreparazione
        self.pronte = pronte
        self.inAttesa = inAttesa
    }
}

/// Calcola il riepilogo dalle righe vive a un dato istante.
public func kitchenOverview(from lines: [KitchenLine], now: Date) -> KitchenOverview {
    let orders = Set(lines.map(\.orderId))
    let partite = lines.filter { !$0.isHeld }
    let oldest = partite.map { now.timeIntervalSince($0.waitingSince) }.max() ?? 0
    func count(_ s: OrderLineStatus) -> Int { partite.filter { $0.status == s }.count }
    return KitchenOverview(
        ticketCount: orders.count,
        oldestWaitSeconds: max(0, oldest),
        inviate: count(.inviata),
        inPreparazione: count(.inPreparazione),
        pronte: count(.pronta),
        inAttesa: lines.count - partite.count)
}
