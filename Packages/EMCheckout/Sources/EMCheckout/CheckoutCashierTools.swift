public import Foundation
public import EMCore
import EMHardwareKit
import EMFiscalIT
public import EMMoney

/// Preconto non fiscale costruito dallo stato corrente del checkout.
///
/// Non sostituisce il documento fiscale: serve per sala, cortesia, customer
/// display e conferma operatore prima dell'emissione sulla RT.
public struct CheckoutCourtesyBill: Sendable, Equatable {
    public let lines: [BillItem]
    public let covers: Int
    public let coverCharge: Money
    public let total: Money
    public let paidTotal: Money
    public let outstanding: Money
    public let payments: [Payment]
    public let customerName: String?

    public init(session: CheckoutSession, registerSummary: CheckoutRegisterSummary) {
        self.lines = session.bill.lines
        self.covers = session.bill.covers
        self.coverCharge = session.bill.coverCharge
        self.total = session.bill.total
        self.paidTotal = registerSummary.paidTotal
        self.outstanding = registerSummary.outstanding
        self.payments = session.payments
        self.customerName = session.customer?.name
    }
}

/// Proposta di mancia separata dal totale fiscale del conto.
struct CheckoutTipQuote: Sendable, Equatable {
    public let baseTotal: Money
    public let tip: Money
    public let grandTotal: Money

    public init(baseTotal: Money, tip: Money) {
        let mancia = max(tip, .zero)
        self.baseTotal = baseTotal
        self.tip = mancia
        // La somma satura: l'invariante sta qui e non nel chiamante, così nessuna
        // percentuale passata da fuori può far cadere il processo.
        self.grandTotal = addMoney(baseTotal, mancia)
    }
}

/// Proposta di sconto manuale da approvare prima di persistere modifiche al conto.
struct CheckoutManualDiscountQuote: Sendable, Equatable {
    public let baseTotal: Money
    public let discount: Money
    public let discountedTotal: Money

    public init(baseTotal: Money, discount: Money) {
        let clampedDiscount = min(max(discount, .zero), baseTotal)
        self.baseTotal = baseTotal
        self.discount = clampedDiscount
        self.discountedTotal = baseTotal - clampedDiscount
    }
}

/// Nota operativa associabile al checkout per audit e supporto.
public struct CheckoutOperatorNote: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let staffId: UUID?
    public let message: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        staffId: UUID?,
        message: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.staffId = staffId
        self.message = message
        self.createdAt = createdAt
    }
}

/// Stato di lock operativo per evitare che due casse modifichino lo stesso conto.
public enum CheckoutSessionLockStatus: Sendable, Equatable {
    case unlocked
    case locked(stationName: String, staffName: String?, acquiredAt: Date)
    case stale(stationName: String, acquiredAt: Date)

    public var allowsLocalActions: Bool {
        switch self {
        case .unlocked, .stale:
            true
        case .locked:
            false
        }
    }

}

/// Comando checkout serializzabile da mettere in coda quando il backend non è disponibile.
public enum CheckoutOfflineCommand: Identifiable, Sendable, Equatable {
    case recordPayment(id: UUID, method: PaymentMethodDB, amount: Money, posReference: String?)
    case voidPayment(id: UUID, paymentId: UUID)
    case attachCustomer(id: UUID, customerId: UUID?)
    case addOperatorNote(CheckoutOperatorNote)

    public var id: UUID {
        switch self {
        case .recordPayment(let id, _, _, _), .voidPayment(let id, _), .attachCustomer(let id, _):
            id
        case .addOperatorNote(let note):
            note.id
        }
    }
}

/// Calcola una mancia percentuale senza alterare il documento fiscale.
///
/// La percentuale è un parametro pubblico: arriva da UI, intent o integrazioni, e
/// non ha un tetto naturale. Il calcolo satura invece di andare in overflow —
/// perché su una cassa un valore assurdo deve dare un preventivo assurdo, non far
/// morire il processo a metà di un incasso.
func checkoutTipQuote(baseTotal: Money, percentage: Int) -> CheckoutTipQuote {
    CheckoutTipQuote(baseTotal: baseTotal, tip: percentageOfMoney(baseTotal, percent: percentage))
}

/// Calcola uno sconto percentuale manuale da sottoporre a policy/autorizzazione esterna.
func checkoutDiscountQuote(baseTotal: Money, percentage: Int) -> CheckoutManualDiscountQuote {
    CheckoutManualDiscountQuote(baseTotal: baseTotal, discount: percentageOfMoney(baseTotal, percent: percentage))
}

// MARK: - Aritmetica del denaro che non fa cadere la cassa
//
// I centesimi sono `Int` e le moltiplicazioni qui sotto hanno tutte un fattore
// che arriva da fuori: quantità di riga, numero di buoni, percentuali passate da
// UI o da un'integrazione. Nessuna di quelle strade garantisce un risultato che
// stia in un `Int`, e in Swift un overflow non è un valore sbagliato: è la fine
// del processo. Su una cassa significa perdere il conto a metà di un incasso,
// che è peggio di qualunque numero assurdo mostrato a schermo.

/// La somma di due importi, che satura invece di andare in overflow.
func addMoney(_ lhs: Money, _ rhs: Money) -> Money {
    let (sum, overflow) = lhs.cents.addingReportingOverflow(rhs.cents)
    guard !overflow else { return Money(cents: rhs.cents > 0 ? .max : .min) }
    return Money(cents: sum)
}

/// La differenza fra due importi, che satura invece di andare in overflow.
func subtractMoney(_ lhs: Money, _ rhs: Money) -> Money {
    let (difference, overflow) = lhs.cents.subtractingReportingOverflow(rhs.cents)
    guard !overflow else { return Money(cents: rhs.cents > 0 ? .min : .max) }
    return Money(cents: difference)
}

/// Il prodotto di un importo per una quantità, che satura invece di andare in overflow.
func multiplyMoney(_ amount: Money, by count: Int) -> Money {
    let (product, overflow) = amount.cents.multipliedReportingOverflow(by: count)
    guard !overflow else { return Money(cents: (amount.cents < 0) != (count < 0) ? .min : .max) }
    return Money(cents: product)
}

/// Una percentuale di un importo, che satura invece di andare in overflow.
func percentageOfMoney(_ amount: Money, percent: Int) -> Money {
    let clamped = max(0, percent)
    let (product, overflow) = amount.cents.multipliedReportingOverflow(by: clamped)
    guard !overflow else { return Money(cents: amount.cents < 0 ? .min : .max) }
    return Money(cents: product / 100)
}
