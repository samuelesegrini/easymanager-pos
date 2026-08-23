public import Foundation
public import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// Una voce del conto: una riga d'ordine vista dalla cassa.
@DebugDescription
public struct BillItem: Identifiable, Sendable, Equatable, CustomDebugStringConvertible {
    /// L'`id` della riga d'ordine (`order_line`) da cui nasce la voce.
    public let id: UUID
    /// Il nome del piatto, come mostrato in cassa e stampato sul documento.
    public let name: String
    /// Quante unità di questa voce.
    public let quantity: Int
    /// Il prezzo di una singola unità, congelato al momento dell'ordine.
    public let unitPrice: Money
    /// L'aliquota IVA **in percentuale** (es. `10.00`, `22.00`), da mappare sul
    /// reparto fiscale con ``FiscalProfile``.
    public let vatRate: Double
    /// Il totale della voce: prezzo unitario per quantità.
    public var total: Money { multiplyMoney(unitPrice, by: quantity) }

    public var debugDescription: String { "\(quantity)x \(name)" }
}

/// Un problema strutturale del conto importato o costruito per la cassa.
public enum BillValidationError: Error, Equatable, Sendable {
    /// I coperti non possono essere negativi.
    case negativeCovers(Int)
    /// La tariffa del coperto non può essere negativa.
    case negativeCoverChargeCents(Int)
    /// Lo sconto di conto non può essere negativo: sarebbe un ricarico travestito.
    case negativeDiscountCents(Int)
    /// Una riga d'ordine deve avere quantità positiva.
    case invalidLineQuantity(id: UUID, quantity: Int)
    /// Una riga d'ordine non può avere prezzo unitario negativo.
    case negativeLineUnitPrice(id: UUID, cents: Int)
    /// L'aliquota IVA non può essere negativa.
    case negativeLineVatRate(id: UUID, vatRate: Double)
}

/// Un conto che ha superato la validazione strutturale.
public struct ValidatedBill: Sendable, Equatable, CustomDebugStringConvertible {
    public let bill: Bill

    public init(_ bill: Bill) throws(CheckoutInputError) {
        try bill.validate()
        self.bill = bill
    }

    public var debugDescription: String { bill.debugDescription }
}

/// Il conto di un ordine: le sue righe, il coperto e il totale.
@DebugDescription
public struct Bill: Sendable, Equatable, CustomDebugStringConvertible {
    public let lines: [BillItem]
    /// I coperti dell'ordine.
    public let covers: Int
    /// La tariffa di coperto **congelata sull'ordine** all'apertura (§Task 3):
    /// ritoccare il coperto della sala a servizio iniziato non muove i conti già
    /// aperti. `0` per asporto, delivery e sale senza coperto.
    public let coverChargeCents: Int
    /// Lo sconto manuale applicato all'intero conto, in centesimi. Mai negativo,
    /// mai oltre l'imponibile: ``discount`` lo limita.
    ///
    /// Vive sull'ordine, non sulla riga, ed è **il server a conoscerlo**: se il
    /// conto costruito in cassa lo ignorasse, la cassa chiederebbe più di quanto
    /// `record_payment` considera dovuto, chiuderebbe l'ordine in anticipo e
    /// mostrerebbe un residuo che nessuno può più incassare.
    public let discountCents: Int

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
    ///   - discountCents: Lo sconto manuale sull'ordine, in centesimi; `0` quando
    ///     non ce n'è. Anche questo senza default, e per la stessa ragione del
    ///     coperto: lo zero implicito è un valore *plausibile*, ed è proprio
    ///     quello che rende l'omissione invisibile finché non costa denaro.
    public init(lines: [OrderLine], covers: Int, coverChargeCents: Int, discountCents: Int) {
        self.lines = lines.map {
            BillItem(id: $0.id, name: $0.itemName, quantity: $0.quantity,
                     unitPrice: Money(cents: $0.unitPriceCents), vatRate: $0.vatRate)
        }
        self.covers = covers
        self.coverChargeCents = coverChargeCents
        self.discountCents = discountCents
    }

    /// Costruisce il conto prendendo dall'ordine **tutti** gli importi che stanno
    /// sull'ordine e non sulle righe: coperti, tariffa di coperto e sconto.
    ///
    /// Da preferire all'inizializzatore per parti quando l'ordine c'è. Tre numeri
    /// passati a mano sono tre occasioni di prenderne uno dalla fonte sbagliata o
    /// di dimenticarne uno quando se ne aggiunge un quarto; qui la fonte è una
    /// sola e non si può disallineare.
    public init(lines: [OrderLine], order: Order) {
        self.init(
            lines: lines,
            covers: order.covers,
            coverChargeCents: order.coverChargeCents,
            discountCents: order.discountCents
        )
    }

    @available(*, unavailable, message: "Passa sempre covers, coverChargeCents e discountCents: ometterli produce un conto sbagliato. Con un Order a disposizione usa Bill(lines:order:).")
    public init(lines: [OrderLine]) {
        self.init(lines: lines, covers: 0, coverChargeCents: 0, discountCents: 0)
    }

    /// Il coperto del conto: coperti per tariffa. `.zero` quando non si applica,
    /// e allora non deve comparire da nessuna parte — né sul conto né in cassa.
    public var coverCharge: Money { multiplyMoney(Money(cents: coverChargeCents), by: covers) }

    /// L'imponibile del conto: le righe più il coperto, **prima** dello sconto.
    ///
    /// È la base su cui lo sconto si ripartisce fra i reparti, ed è il totale che
    /// il preconto mostra sopra la riga di sconto.
    public var grossTotal: Money { lines.reduce(coverCharge) { addMoney($0, $1.total) } }

    /// Lo sconto effettivamente applicabile: mai negativo, mai oltre l'imponibile.
    ///
    /// Il limite sta qui e non nel chiamante: uno sconto oltre il conto darebbe un
    /// totale negativo, e un totale negativo alla RT è un documento che non si
    /// può battere.
    public var discount: Money { min(max(Money(cents: discountCents), .zero), grossTotal) }

    /// Quanto è dovuto: le righe più il coperto, meno lo sconto.
    public var total: Money { subtractMoney(grossTotal, discount) }

    /// Tutti gli errori strutturali presenti nel conto.
    public var validationErrors: [BillValidationError] {
        var errors: [BillValidationError] = []
        if covers < 0 {
            errors.append(.negativeCovers(covers))
        }
        if coverChargeCents < 0 {
            errors.append(.negativeCoverChargeCents(coverChargeCents))
        }
        if discountCents < 0 {
            errors.append(.negativeDiscountCents(discountCents))
        }
        for line in lines {
            if line.quantity <= 0 {
                errors.append(.invalidLineQuantity(id: line.id, quantity: line.quantity))
            }
            if line.unitPrice.cents < 0 {
                errors.append(.negativeLineUnitPrice(id: line.id, cents: line.unitPrice.cents))
            }
            if line.vatRate < 0 {
                errors.append(.negativeLineVatRate(id: line.id, vatRate: line.vatRate))
            }
        }
        return errors
    }

    /// Verifica il conto e restituisce errori tipizzati invece di accettare dati
    /// importati incoerenti nel flusso fiscale.
    public func validate() throws(CheckoutInputError) {
        let errors = validationErrors
        guard errors.isEmpty else { throw CheckoutInputError.invalidBill(errors) }
    }

    /// Verifica il conto e lo incapsula in un valore marcato come validato.
    public func validated() throws(CheckoutInputError) -> ValidatedBill {
        try ValidatedBill(self)
    }

    public var debugDescription: String {
        "Bill(covers: \(covers), coverChargeCents: \(coverChargeCents), discountCents: \(discountCents))"
    }
}

/// Quanto resta da incassare: totale meno i pagamenti già registrati.
public func outstanding(total: Money, payments: [Payment]) -> Money {
    subtractMoney(total, payments.reduce(Money.zero) { addMoney($0, Money(cents: $1.amountCents)) })
}

/// Il subtotale delle righe selezionate (split "per consumazione"), **senza**
/// coperto: il coperto non appartiene a nessuna riga. Per lo split completo,
/// coperto incluso, si usa ``splitByConsumption(_:parts:)``.
public func subtotal(of lineIDs: Set<UUID>, in bill: Bill) -> Money {
    bill.lines.filter { lineIDs.contains($0.id) }.reduce(Money.zero) { addMoney($0, $1.total) }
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
    return min(multiplyMoney(value, by: count), outstanding)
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
