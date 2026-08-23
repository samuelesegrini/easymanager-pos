public import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// Totali di cassa per la sessione di checkout corrente.
///
/// Il riepilogo è intenzionalmente indipendente dalla UI. Le app possono usarlo
/// per mostrare un pannello cassa, riconciliare un turno, stampare report
/// operatore o pilotare integrazioni hardware senza duplicare la logica di
/// aggregazione dei pagamenti.
public struct CheckoutRegisterSummary: Sendable, Equatable {
    /// Totale del conto in fase di incasso.
    public let billTotal: Money

    /// Totale già incassato su tutti i metodi di pagamento.
    public let paidTotal: Money

    /// Importo residuo dopo i pagamenti registrati.
    public let outstanding: Money

    /// Totali incassati raggruppati per metodo di pagamento.
    public let totalsByMethod: [PaymentMethodDB: Money]

    /// Resto dovuto dall'ultimo sovrapagamento in contanti accettato.
    public let lastChangeDue: Money

    /// Totale incassato in contanti.
    public var cashTotal: Money { total(for: .contanti) }

    /// Totale incassato elettronicamente.
    public var electronicTotal: Money { total(for: .pos) }

    /// Totale incassato tramite buoni pasto.
    public var voucherTotal: Money { total(for: .buonoPasto) }

    /// Totale incassato con metodi fuori dal set contanti/carta/buoni.
    public var otherTotal: Money { total(for: .altro) }

    /// Crea un riepilogo cassa da valori già aggregati.
    public init(
        billTotal: Money,
        paidTotal: Money,
        outstanding: Money,
        totalsByMethod: [PaymentMethodDB: Money],
        lastChangeDue: Money = .zero
    ) {
        self.billTotal = billTotal
        self.paidTotal = paidTotal
        self.outstanding = outstanding
        self.totalsByMethod = totalsByMethod
        self.lastChangeDue = lastChangeDue
    }

    /// Restituisce il totale incassato per un metodo di pagamento specifico.
    public func total(for method: PaymentMethodDB) -> Money {
        totalsByMethod[method] ?? .zero
    }
}

/// Costruisce i totali di cassa per una sessione di checkout.
///
/// - Parameters:
///   - session: Sessione di checkout corrente da riepilogare.
///   - lastChangeDue: Resto dovuto dall'ultimo pagamento in contanti, se presente.
/// - Returns: Un riepilogo raggruppato per metodo, adatto a pannelli UI e riconciliazione.
public func checkoutRegisterSummary(
    for session: CheckoutSession,
    lastChangeDue: Money = .zero
) -> CheckoutRegisterSummary {
    let totals = session.payments.reduce(into: [PaymentMethodDB: Money]()) { partialResult, payment in
        partialResult[payment.method, default: .zero] =
            addMoney(partialResult[payment.method, default: .zero], Money(cents: payment.amountCents))
    }

    return CheckoutRegisterSummary(
        billTotal: session.bill.total,
        paidTotal: session.payments.reduce(.zero) { addMoney($0, Money(cents: $1.amountCents)) },
        outstanding: session.outstanding,
        totalsByMethod: totals,
        lastChangeDue: lastChangeDue
    )
}
