import Foundation
import Observation
import EMCore
import EMHardwareKit

/// Il modello del conto alla cassa: carica righe e pagamenti, incassa (contanti o
/// elettronico, con o senza terminale), e al saldo batte UN documento fiscale,
/// timbrandone il numero, e il conto si chiude.
///
/// Un solo scontrino per ordine in v1: i pagamenti (anche split/misti) diventano
/// le righe pagamento del documento battuto al saldo. Il POS reale si usa quando
/// `terminal` è presente; altrimenti l'esito elettronico si registra a mano.
@MainActor
@Observable
public final class CheckoutModel {
    public private(set) var bill = Bill(lines: [])
    public private(set) var payments: [Payment] = []
    public private(set) var lastError: String?

    private let orderId: UUID
    private let staffId: UUID?
    private let orders: OrderRepository
    private let checkout: CheckoutRepository
    private let fiscal: any FiscalRegister
    private let terminal: (any PaymentTerminal)?

    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?) {
        self.orderId = orderId
        self.staffId = staffId
        self.orders = OrderRepository(client: client)
        self.checkout = CheckoutRepository(client: client)
        self.fiscal = fiscal
        self.terminal = terminal
    }

    /// Quanto resta da incassare.
    public var outstanding: Money { Checkout.outstanding(total: bill.total, payments: payments) }

    /// Carica righe e pagamenti dell'ordine.
    public func load() async {
        do {
            bill = Bill(lines: try await orders.lines(orderId: orderId))
            payments = try await checkout.payments(orderId: orderId)
        } catch { lastError = String(describing: error) }
    }

    /// Incassa una quota in contanti.
    public func takeCash(_ amount: Money) async {
        await record(method: .contanti, amount: amount, posReference: nil)
    }

    /// Incassa una quota elettronica. Con un terminale configurato la manda al POS
    /// (importo non ridigitato); l'esito decide se si registra. Senza terminale
    /// (POS manuale) si registra come approvata col riferimento passato.
    /// - Returns: L'esito del terminale, o `.approved` (manuale).
    @discardableResult
    public func takeElectronic(_ amount: Money, manualReference: String? = nil) async -> PaymentOutcome {
        let outcome: PaymentOutcome
        if let terminal {
            do { outcome = try await terminal.pay(amount) }
            catch let e as HardwareError { lastError = e.displayMessage; return .declined(reason: e.displayMessage) }
            catch { lastError = String(describing: error); return .declined(reason: "terminale non raggiungibile") }
        } else {
            outcome = .approved(reference: manualReference ?? "manuale")
        }
        if case .approved(let ref) = outcome {
            await record(method: .pos, amount: amount, posReference: ref)
        }
        return outcome
    }

    /// Batte lo scontrino di tutto il conto e ne timbra il numero. Solo a saldo.
    public func settle() async throws {
        guard outstanding <= .zero else { throw CheckoutError.notFullyPaid(missing: outstanding) }
        let receipt = buildFiscalReceipt(bill: bill, payments: payments)
        let out = try await fiscal.receipt(receipt)     // errori fiscali risalgono al chiamante
        try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
        await load()
    }

    private func record(method: PaymentMethodDB, amount: Money, posReference: String?) async {
        guard amount.cents > 0 else { return }
        do {
            _ = try await checkout.recordPayment(
                orderId: orderId, method: method, amountCents: amount.cents,
                posReference: posReference, fiscalDocument: nil,
                staffId: staffId, customerId: nil)
            payments = try await checkout.payments(orderId: orderId)
        } catch { lastError = String(describing: error) }
    }
}

public enum CheckoutError: Error, Equatable { case notFullyPaid(missing: Money) }
