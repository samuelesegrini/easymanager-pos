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
    public private(set) var bill = Bill(lines: [], covers: 0, coverChargeCents: 0)
    public private(set) var payments: [Payment] = []
    public private(set) var lastError: String?

    /// Il cliente loyalty agganciato al conto: i pagamenti lo portano con sé, così
    /// i punti maturano sul database senza che la cassa debba ricordarsene.
    public private(set) var customer: CustomerPoints?
    /// Le regole punti configurate, per sapere quanto vale un punto in sconto.
    public private(set) var loyaltySettings: LoyaltySettings = .standard

    private let orderId: UUID
    private let staffId: UUID?
    private let orders: OrderRepository
    private let checkout: CheckoutRepository
    private let loyalty: LoyaltyRepository
    private let fiscal: any FiscalRegister
    private let terminal: (any PaymentTerminal)?

    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?) {
        self.orderId = orderId
        self.staffId = staffId
        self.orders = OrderRepository(client: client)
        self.checkout = CheckoutRepository(client: client)
        self.loyalty = LoyaltyRepository(client: client)
        self.fiscal = fiscal
        self.terminal = terminal
    }

    /// Quanto resta da incassare.
    public var outstanding: Money { EMCheckout.outstanding(total: bill.total, payments: payments) }

    /// Carica ordine, righe, pagamenti e regole punti.
    ///
    /// L'ordine si legge **insieme** alle righe perché è lui a portare coperti e
    /// tariffa congelata: il dovuto che il server pretende in `record_payment`
    /// sono le righe più il coperto, e un conto costruito sulle sole righe
    /// resterebbe corto: la cassa crederebbe di essere a saldo, batterebbe uno
    /// scontrino senza coperto e l'ordine non si chiuderebbe, lasciando il tavolo
    /// occupato per sempre (indice `orders_one_open_per_table`).
    public func load() async {
        do {
            async let ordine = orders.order(id: orderId)
            async let righe = orders.lines(orderId: orderId)
            let letto = try await ordine
            bill = Bill(lines: try await righe,
                        covers: letto.covers, coverChargeCents: letto.coverChargeCents)
            payments = try await checkout.payments(orderId: orderId)
            loyaltySettings = (try? await loyalty.settings()) ?? .standard
        } catch { lastError = String(describing: error) }
    }

    /// Aggancia (o stacca, con `nil`) il cliente loyalty al conto.
    public func attachCustomer(_ customer: CustomerPoints?) {
        self.customer = customer
    }

    /// Cerca la tessera e la aggancia al conto; `false` se non è censita.
    @discardableResult
    public func attachCard(_ code: String) async -> Bool {
        do {
            guard let found = try await loyalty.byCard(code) else { return false }
            customer = found
            return true
        } catch {
            lastError = String(describing: error)
            return false
        }
    }

    /// Quanti punti si possono riscattare adesso: mai più del saldo, mai più di
    /// quanto resta da pagare (uno sconto oltre il conto darebbe resto in regalo).
    ///
    /// La stessa regola vive in `EMLoyalty.maxRedeemable`, che è la versione
    /// canonica: qui è ripetuta in due righe perché i pacchetti feature non si
    /// importano fra loro (spec §4), e spostarla in `EMCore` per due righe
    /// sarebbe peggio del duplicato.
    public var redeemablePoints: Int {
        guard let customer, loyaltySettings.pointValueCents > 0, outstanding > .zero else { return 0 }
        return min(customer.punti, outstanding.cents / loyaltySettings.pointValueCents)
    }

    /// Riscatta punti: scala il saldo sul database e registra lo sconto come
    /// importo non riscosso, che sul documento fiscale diventa `nonRiscosso`.
    public func redeem(points: Int) async {
        guard let customer, points > 0 else { return }
        do {
            let cents = try await loyalty.redeem(customerId: customer.id, points: points)
            guard cents > 0 else { return }
            await record(method: .altro, amount: Money(cents: cents), posReference: nil)
            // Ricarica il saldo: dopo il riscatto il cliente ha meno punti.
            self.customer = try await loyalty.byId(customer.id)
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

    /// Batte lo scontrino di tutto il conto, ne timbra il numero sull'incasso e
    /// lo registra nel registro fiscale. Solo a saldo.
    ///
    /// La registrazione **non** è in transazione con la battitura: se l'app
    /// muore fra le due, il documento esiste sulla RT e non nel registro. È il
    /// male minore fra i due possibili — l'ordine inverso creerebbe nel registro
    /// documenti mai usciti dalla stampante, che è peggio. L'incoerenza si vede
    /// (un numero della RT che nel registro manca) e si rimedia da Documenti.
    ///
    /// La registrazione è `try?` di proposito: un registro che non risponde non
    /// deve far fallire un incasso già battuto sulla RT e già saldato.
    public func settle() async throws {
        guard outstanding <= .zero else { throw CheckoutError.notFullyPaid(missing: outstanding) }
        let receipt = buildFiscalReceipt(bill: bill, payments: payments)
        let out = try await fiscal.receipt(receipt)     // errori fiscali risalgono al chiamante
        try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
        _ = try? await checkout.recordFiscalDocument(
            kind: .scontrino, orderId: orderId, parentDocumentId: nil,
            docNumber: out.documentNumber, totalCents: bill.total.cents,
            transmissionStatus: TransmissionStatus(rawValue: out.transmission.rawValue) ?? .sconosciuto,
            transmissionDetail: out.transmissionDetail, rawResponse: out.rawResponse,
            staffId: staffId)
        await load()
    }

    private func record(method: PaymentMethodDB, amount: Money, posReference: String?) async {
        guard amount.cents > 0 else { return }
        do {
            _ = try await checkout.recordPayment(
                orderId: orderId, method: method, amountCents: amount.cents,
                posReference: posReference, fiscalDocument: nil,
                staffId: staffId, customerId: customer?.id)
            payments = try await checkout.payments(orderId: orderId)
        } catch { lastError = String(describing: error) }
    }
}

public enum CheckoutError: Error, Equatable { case notFullyPaid(missing: Money) }
