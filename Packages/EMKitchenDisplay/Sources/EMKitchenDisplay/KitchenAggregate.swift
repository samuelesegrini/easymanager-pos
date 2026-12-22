public import Foundation

/// Una voce della vista aggregata: quante unità dello stesso piatto (con le stesse
/// varianti) sono da fare nel reparto, e da quando aspetta la più vecchia (colore).
public struct KitchenAggregate: Identifiable, Sendable, Equatable {
    /// Chiave piatto + varianti, stabile per il diffing della lista.
    public let id: String
    public let itemName: String
    public let variants: [OrderVariant]
    public let totalQuantity: Int
    public let oldestCreatedAt: Date

    public init(id: String, itemName: String, variants: [OrderVariant],
                totalQuantity: Int, oldestCreatedAt: Date) {
        self.id = id
        self.itemName = itemName
        self.variants = variants
        self.totalQuantity = totalQuantity
        self.oldestCreatedAt = oldestCreatedAt
    }
}

/// Somma le righe per piatto + varianti (il friggitore vede "8 fritture"),
/// contando solo il lavoro ancora da fare (`inviata`/`in preparazione`). Le pronte
/// non si sommano: sono già fatte, aspettano solo il ritiro. Nemmeno quelle di una
/// portata non ancora chiamata: contarle farebbe buttare otto fritture in anticipo.
public func kitchenAggregates(from lines: [KitchenLine]) -> [KitchenAggregate] {
    func key(_ l: KitchenLine) -> String {
        let v = l.variants
            .map { "\($0.name):\($0.priceDeltaCents)" }
            .sorted()
            .joined(separator: "|")
        return "\(l.itemName)#\(v)"
    }

    let todo = lines.filter {
        !$0.isHeld && ($0.status == .inviata || $0.status == .inPreparazione)
    }
    return Dictionary(grouping: todo, by: key).map { key, group in
        KitchenAggregate(
            id: key,
            itemName: group[0].itemName,
            variants: group[0].variants,
            totalQuantity: group.reduce(0) { $0 + $1.quantity },
            oldestCreatedAt: group.map(\.waitingSince).min()!  // group non vuoto
        )
    }
    .sorted { $0.oldestCreatedAt < $1.oldestCreatedAt }
}
