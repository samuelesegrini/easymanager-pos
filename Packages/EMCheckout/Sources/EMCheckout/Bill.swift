import Foundation
import EMCore
import EMHardwareKit

/// Una voce del conto: una riga d'ordine vista dalla cassa.
public struct BillItem: Identifiable, Sendable, Equatable {
    /// L'`id` della riga d'ordine (`order_line`) da cui nasce la voce.
    public let id: UUID
    /// Il nome del piatto, come mostrato in cassa e stampato sul documento.
    public let name: String
    /// Quante unità di questa voce.
    public let quantity: Int
    /// Il prezzo di una singola unità, congelato al momento dell'ordine.
    public let unitPrice: Money
    /// L'aliquota IVA **in percentuale** (es. `10.00`, `22.00`), da mappare sul
    /// reparto fiscale con ``fiscalDepartment(forVat:)``.
    public let vatRate: Double
    /// Il totale della voce: prezzo unitario per quantità.
    public var total: Money { Money(cents: unitPrice.cents * quantity) }
}

/// Il conto di un ordine: le sue righe, il coperto e il totale.
public struct Bill: Sendable, Equatable {
    public let lines: [BillItem]
    /// I coperti dell'ordine.
    public let covers: Int
    /// La tariffa di coperto **congelata sull'ordine** all'apertura (§Task 3):
    /// ritoccare il coperto della sala a servizio iniziato non muove i conti già
    /// aperti. `0` per asporto, delivery e sale senza coperto.
    public let coverChargeCents: Int

    /// Costruisce il conto.
    ///
    /// `covers` e `coverChargeCents` **non hanno un default**, di proposito: con
    /// lo zero implicito un chiamante che non li passava compilava in silenzio e
    /// mostrava un conto corto del coperto (è successo: `CheckoutModel` costruiva
    /// `Bill(lines:)` e basta). Su denaro l'omissione dev'essere un errore di
    /// compilazione, non un valore plausibile.
    /// - Parameters:
    ///   - lines: Le righe d'ordine da mostrare.
    ///   - covers: I coperti dell'ordine.
    ///   - coverChargeCents: La tariffa congelata sull'ordine, in centesimi; `0`
    ///     per asporto, delivery e sale senza coperto.
    public init(lines: [OrderLine], covers: Int, coverChargeCents: Int) {
        self.lines = lines.map {
            BillItem(id: $0.id, name: $0.itemName, quantity: $0.quantity,
                     unitPrice: Money(cents: $0.unitPriceCents), vatRate: $0.vatRate)
        }
        self.covers = covers
        self.coverChargeCents = coverChargeCents
    }

    /// Il coperto del conto: coperti per tariffa. `.zero` quando non si applica,
    /// e allora non deve comparire da nessuna parte — né sul conto né in cassa.
    public var coverCharge: Money { Money(cents: covers * coverChargeCents) }

    /// Quanto è dovuto: le righe più il coperto.
    public var total: Money { lines.reduce(coverCharge) { $0 + $1.total } }
}

/// Quanto resta da incassare: totale meno i pagamenti già registrati.
public func outstanding(total: Money, payments: [Payment]) -> Money {
    total - payments.reduce(Money.zero) { $0 + Money(cents: $1.amountCents) }
}

/// Il subtotale delle righe selezionate (split "per consumazione"), **senza**
/// coperto: il coperto non appartiene a nessuna riga. Per lo split completo,
/// coperto incluso, si usa ``splitByConsumption(_:parts:)``.
public func subtotal(of lineIDs: Set<UUID>, in bill: Bill) -> Money {
    bill.lines.filter { lineIDs.contains($0.id) }.reduce(Money.zero) { $0 + $1.total }
}

/// Quanto vale, sul conto, un pugno di buoni pasto.
///
/// Mai più di quanto resta da pagare: un buono da 8,00 € su un conto da 6,00 €
/// vale 6,00 €, e i 2,00 € non tornano indietro. È la differenza fra un buono e
/// il contante, ed è il motivo per cui questa funzione esiste invece di una
/// moltiplicazione fatta a schermo — registrare il valore pieno gonfierebbe
/// l'incasso di denaro che nessuno ha ricevuto.
/// - Parameters:
///   - value: Il valore facciale di un buono.
///   - count: Quanti buoni consegna il cliente.
///   - outstanding: Quanto resta da incassare.
/// - Returns: L'importo da registrare come pagamento.
public func voucherAmount(value: Money, count: Int, outstanding: Money) -> Money {
    guard count > 0, value > .zero, outstanding > .zero else { return .zero }
    return Money(cents: min(value.cents * count, outstanding.cents))
}

/// Lo split "per consumazione": ognuno paga le righe che ha spuntato, più la sua
/// quota di coperto.
///
/// È l'unico split che non parte dal totale — conto intero e split per importo lo
/// includono già — quindi è l'unico dove il coperto potrebbe sparire. Il coperto
/// non è di nessuna riga: si divide per il numero di parti come alla romana, col
/// resto sulle prime, così **la somma delle parti fa esattamente il dovuto** e
/// l'ordine si chiude davvero (se restasse sotto, il tavolo resterebbe occupato
/// per sempre).
///
/// - Parameters:
///   - bill: Il conto da dividere.
///   - parts: Le righe spuntate da ciascun pagante. Se non coprono tutte le righe
///     del conto, la somma delle quote resta — di proposito — sotto il totale:
///     è un conto diviso a metà strada, non un conto saldato.
/// - Returns: Una quota per parte, nello stesso ordine.
public func splitByConsumption(_ bill: Bill, parts: [Set<UUID>]) -> [Money] {
    guard !parts.isEmpty else { return [] }
    let coverQuotas = splitEqually(bill.coverCharge, ways: parts.count)
    return zip(parts, coverQuotas).map { subtotal(of: $0, in: bill) + $1 }
}
