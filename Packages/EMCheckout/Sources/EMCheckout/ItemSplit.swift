public import Foundation
public import EMMoney

/// Il conto diviso per piatti, un pagante alla volta.
///
/// Tiene il conto dei pezzi e dei coperti già pagati: chi paga dopo sceglie fra
/// quelli rimasti, e lo stesso piatto non si incassa due volte. Una riga «2x
/// Birra» si divide in due birre.
///
/// Lo sconto del conto si ripartisce in proporzione. Ogni quota è la differenza
/// fra il dovuto cumulato prima e dopo, e l'ultimo pagante chiude il residuo:
/// così **la somma delle quote fa esattamente il dovuto**.
///
/// Vive quanto la schermata: la ripartizione serve a decidere gli importi, e
/// sul server arrivano pagamenti come tutti gli altri.
public struct ItemSplit: Sendable, Equatable {
    private struct Share: Sendable, Equatable {
        var lines: [UUID: Int] = [:]
        var covers = 0
        var isEmpty: Bool { covers == 0 && lines.values.allSatisfy { $0 == 0 } }
    }

    private var selected = Share()
    private var paid: [Share] = []

    public init() {}

    /// Quanti pezzi di una riga restano da pagare.
    public func remaining(_ line: BillItem) -> Int {
        max(0, line.quantity - paid.reduce(0) { $0 + ($1.lines[line.id] ?? 0) })
    }

    /// Quanti coperti restano da pagare; `0` se il conto non ne addebita.
    public func remainingCovers(in bill: Bill) -> Int {
        guard bill.coverChargeCents > 0 else { return 0 }
        return max(0, bill.covers - paid.reduce(0) { $0 + $1.covers })
    }

    /// I pezzi scelti dal pagante di adesso.
    public func selection(_ line: BillItem) -> Int {
        min(selected.lines[line.id] ?? 0, remaining(line))
    }

    /// I coperti scelti dal pagante di adesso.
    public func selectedCovers(in bill: Bill) -> Int {
        min(selected.covers, remainingCovers(in: bill))
    }

    public mutating func select(_ quantity: Int, of line: BillItem) {
        selected.lines[line.id] = min(max(0, quantity), remaining(line))
    }

    public mutating func selectCovers(_ covers: Int, in bill: Bill) {
        selected.covers = min(max(0, covers), remainingCovers(in: bill))
    }

    /// Quanto deve il pagante di adesso, sconto compreso e mai oltre il residuo.
    public func amount(in bill: Bill, outstanding: Money) -> Money {
        let chosen = gross(of: selected, in: bill, capped: true)
        guard chosen > 0, outstanding > .zero else { return .zero }
        let before = paid.reduce(0) { $0 + gross(of: $1, in: bill, capped: false) }
        // Chi prende tutto quello che resta chiude il conto, arrotondamenti e
        // pagamenti fatti in altro modo compresi.
        guard before + chosen < bill.grossTotal.cents else { return outstanding }
        let share = due(before + chosen, in: bill) - due(before, in: bill)
        return min(Money(cents: share), outstanding)
    }

    /// Il pagante di adesso ha pagato: i suoi pezzi escono da quelli rimasti.
    public mutating func markPaid(in bill: Bill) {
        var share = Share(covers: selectedCovers(in: bill))
        for line in bill.lines where selection(line) > 0 {
            share.lines[line.id] = selection(line)
        }
        selected = Share()
        guard !share.isEmpty else { return }
        paid.append(share)
    }

    /// L'ultimo pagamento è stato annullato: i suoi pezzi tornano da pagare.
    public mutating func undoLastPaid() {
        _ = paid.popLast()
    }

    private func gross(of share: Share, in bill: Bill, capped: Bool) -> Int {
        let covers = capped ? selectedCovers(in: bill) : share.covers
        return bill.lines.reduce(covers * bill.coverChargeCents) { sum, line in
            let quantity = capped ? selection(line) : (share.lines[line.id] ?? 0)
            return sum + line.unitPrice.cents * quantity
        }
    }

    private func due(_ gross: Int, in bill: Bill) -> Int {
        let total = bill.grossTotal.cents
        guard total > 0 else { return 0 }
        return gross * bill.total.cents / total
    }
}
