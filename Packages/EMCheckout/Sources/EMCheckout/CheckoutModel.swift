public import Foundation
public import Observation
public import EMCore
public import EMHardwareKit

/// Uno snapshot immutabile dello stato corrente della cassa.
public struct CheckoutSession: Sendable, Equatable {
    public let bill: Bill
    public let payments: [Payment]
    public let customer: CustomerPoints?
    public let outstanding: Money
    public let isSuspended: Bool

    nonisolated public init(
        bill: Bill,
        payments: [Payment],
        customer: CustomerPoints?,
        outstanding: Money,
        isSuspended: Bool
    ) {
        self.bill = bill
        self.payments = payments
        self.customer = customer
        self.outstanding = outstanding
        self.isSuspended = isSuspended
    }
}

/// Un errore tipizzato dell'esperienza di cassa.
public enum CheckoutFailure: Error, Equatable, Sendable {
    case checkout(CheckoutError)
    case fiscal(FiscalReceiptValidationError)
    case repository(String)
    case loyalty(String)
    case hardware(String)
    case validation(CheckoutInputError)
    case overpayment(method: PaymentMethodDB, amount: Money, outstanding: Money)

    nonisolated public var displayMessage: String {
        switch self {
        case .checkout(.notFullyPaid(let missing)):
            "Mancano ancora \(missing.cents) centesimi."
        case .checkout(.noCustomer):
            "Aggancia prima un cliente."
        case .checkout(.nothingToSuspend):
            "Non c'è niente da lasciare in sospeso."
        case .fiscal(.unbalancedReceipt):
            "Il documento fiscale non pareggia il totale del conto."
        case .repository(let message), .loyalty(let message), .hardware(let message):
            message
        case .validation(.invalidSplitWays):
            "Il numero di quote deve essere positivo."
        case .validation(.invalidBill):
            "Il conto contiene dati non validi."
        case .overpayment(let method, let amount, let outstanding):
            "Pagamento \(method.rawValue) da \(amount.cents) centesimi rifiutato: restano \(outstanding.cents) centesimi."
        }
    }
}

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
    public private(set) var lastFailure: CheckoutFailure?

    /// Testo pronto per la UI, derivato dallo stato tipizzato.
    public var lastError: String? { lastFailure?.displayMessage }

    /// Il cliente loyalty agganciato al conto: i pagamenti lo portano con sé, così
    /// i punti maturano sul database senza che la cassa debba ricordarsene.
    public private(set) var customer: CustomerPoints?
    /// Le regole punti configurate, per sapere quanto vale un punto in sconto.
    public private(set) var loyaltySettings: LoyaltySettings = .standard
    /// `true` quando questo conto è già stato lasciato in sospeso.
    ///
    /// Cambia cosa esce dalla RT al saldo: non un secondo scontrino di vendita,
    /// ma un documento di **saldo** che richiama quello battuto il giorno del
    /// pasto con l'importo non riscosso. Per una prestazione di servizi quel
    /// secondo documento è dovuto — il momento impositivo IVA è il pagamento
    /// (circolare AdE 3/E del 21/02/2020).
    public private(set) var isSuspended = false

    private let orderId: UUID
    private let staffId: UUID?
    private let orders: OrderRepository
    private let checkout: CheckoutRepository
    private let loyalty: LoyaltyRepository
    private let fiscal: any FiscalRegister
    private let terminal: (any PaymentTerminal)?

    /// Costruisce il modello di un conto. Nulla viene letto qui: le righe, i
    /// pagamenti e le regole punti arrivano con ``load()``, da chiamare in `.task`.
    /// - Parameters:
    ///   - client: Il client verso il database.
    ///   - orderId: L'ordine da incassare.
    ///   - staffId: Chi sta alla cassa; timbrato su ogni pagamento e documento.
    ///   - fiscal: Il registratore telematico che batte i documenti.
    ///   - terminal: Il terminale di pagamento (POS), o `nil` per POS manuale —
    ///     l'esito elettronico si registra a mano.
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

    /// Stato immutabile della sessione corrente, utile per test, preview e diagnosi.
    public var session: CheckoutSession {
        CheckoutSession(
            bill: bill,
            payments: payments,
            customer: customer,
            outstanding: outstanding,
            isSuspended: isSuspended
        )
    }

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
            try bill.validate()
            payments = try await checkout.payments(orderId: orderId)
            loyaltySettings = (try? await loyalty.settings()) ?? .standard
            isSuspended = letto.settledCustomerId != nil && letto.status == .chiuso
            // Un sospeso è già intestato a qualcuno: si aggancia da sé, così il
            // saldo di giorni dopo matura i punti a chi ha mangiato. Senza,
            // riaprendo il conto da «Da saldare» il cliente si perderebbe e
            // l'incasso finirebbe senza nome.
            if let intestatario = letto.settledCustomerId, customer == nil {
                customer = try? await loyalty.byId(intestatario)
            }
            lastFailure = nil
        } catch let error as CheckoutInputError {
            lastFailure = .validation(error)
        } catch {
            lastFailure = .repository(String(describing: error))
        }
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
            lastFailure = nil
            return true
        } catch {
            lastFailure = .loyalty(String(describing: error))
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
            lastFailure = nil
        } catch {
            lastFailure = .loyalty(String(describing: error))
        }
    }

    /// Incassa una quota in buoni pasto.
    ///
    /// L'eccedenza si perde: su un buono non si dà resto, e registrarne il
    /// valore pieno gonfierebbe l'incasso di denaro che nessuno ha ricevuto.
    /// - Parameters:
    ///   - value: Il valore facciale del buono.
    ///   - count: Quanti buoni consegna il cliente.
    public func takeVoucher(value: Money, count: Int) async {
        await record(method: .buonoPasto,
                     amount: voucherAmount(value: value, count: count,
                                           outstanding: outstanding),
                     posReference: nil)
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
        guard canRecordPayment(method: .pos, amount: amount) else {
            return .declined(reason: lastFailure?.displayMessage ?? "importo non valido")
        }

        let outcome: PaymentOutcome
        if let terminal {
            do {
                outcome = try await terminal.pay(amount)
            } catch let error as HardwareError {
                lastFailure = .hardware(error.displayMessage)
                return .declined(reason: error.displayMessage)
            } catch {
                lastFailure = .hardware("terminale non raggiungibile")
                return .declined(reason: "terminale non raggiungibile")
            }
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
        do {
            try bill.validate()
            guard outstanding <= .zero else { throw CheckoutError.notFullyPaid(missing: outstanding) }

            // Il saldo di un conto sospeso NON è un documento come gli altri: è il
            // secondo atto della stessa operazione, e deve richiamare il primo.
            //
            // Per una cessione di beni basterebbe il documento del giorno della
            // consegna. Per una prestazione di servizi no, e la somministrazione di
            // alimenti e bevande lo è (art. 3 c. 2 n. 4 DPR 633/72): il momento
            // impositivo IVA è il pagamento, quindi alla riscossione va emesso un
            // nuovo documento commerciale che richiama gli estremi del precedente
            // (circolare AdE 3/E del 21/02/2020).
            let richiamato = isSuspended ? try? await documentoOriginale() : nil
            let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: payments,
                                                         reference: richiamato.map {
                                                             FiscalReceipt.Reference(
                                                                documentNumber: $0.docNumber ?? "",
                                                                date: $0.docDate)
                                                         })
            let out = try await fiscal.receipt(receipt)     // errori fiscali risalgono al chiamante
            try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
            _ = try? await checkout.recordFiscalDocument(
                kind: isSuspended ? .saldoSospeso : .scontrino,
                orderId: orderId, parentDocumentId: richiamato?.id,
                docNumber: out.documentNumber, totalCents: bill.total.cents,
                transmissionStatus: TransmissionStatus(rawValue: out.transmission.rawValue) ?? .sconosciuto,
                transmissionDetail: out.transmissionDetail, rawResponse: out.rawResponse,
                staffId: staffId)
            await load()
        } catch {
            lastFailure = mapFailure(error, fallback: .repository)
            throw error
        }
    }

    /// Il documento con cui l'operazione era stata registrata, da richiamare nel
    /// saldo. È lo `scontrino` di questo ordine — quello battuto col non
    /// riscosso il giorno del pasto.
    private func documentoOriginale() async throws -> FiscalDocument? {
        try await checkout.fiscalDocuments(orderId: orderId)
            .first { $0.kind == .scontrino }
    }

    /// Lascia il conto in sospeso in capo al cliente agganciato.
    ///
    /// Batte il documento commerciale con l'importo residuo come **non
    /// riscosso** — che è come la legge vuole sia registrato un corrispettivo
    /// non incassato — lo mette nel registro, e solo allora chiude l'ordine
    /// intestandolo al cliente.
    ///
    /// L'ordine dei tre passi conta: se la RT rifiuta, il conto resta aperto e
    /// il tavolo occupato, che è la situazione recuperabile. Chiudere prima e
    /// battere dopo lascerebbe un debito senza documento.
    /// - Throws: ``CheckoutError/noCustomer`` se non c'è un cliente agganciato,
    ///   ``CheckoutError/nothingToSuspend`` se il conto è già saldato, o
    ///   l'errore della RT.
    public func suspend() async throws {
        do {
            try bill.validate()
            guard let customer else { throw CheckoutError.noCustomer }
            guard outstanding > .zero else { throw CheckoutError.nothingToSuspend }
            let receipt = try buildBalancedFiscalReceipt(bill: bill, payments: payments, unpaid: outstanding)
            let out = try await fiscal.receipt(receipt)
            try await checkout.stampFiscalDocument(orderId: orderId, document: out.documentNumber)
            _ = try? await checkout.recordFiscalDocument(
                kind: .scontrino, orderId: orderId, parentDocumentId: nil,
                docNumber: out.documentNumber, totalCents: bill.total.cents,
                transmissionStatus: TransmissionStatus(rawValue: out.transmission.rawValue) ?? .sconosciuto,
                transmissionDetail: out.transmissionDetail, rawResponse: out.rawResponse,
                staffId: staffId)
            try await checkout.suspendOrder(orderId: orderId, customerId: customer.id)
            await load()
        } catch {
            lastFailure = mapFailure(error, fallback: .repository)
            throw error
        }
    }

    private func record(method: PaymentMethodDB, amount: Money, posReference: String?) async {
        guard canRecordPayment(method: method, amount: amount) else { return }
        do {
            _ = try await checkout.recordPayment(
                orderId: orderId, method: method, amountCents: amount.cents,
                posReference: posReference, fiscalDocument: nil,
                staffId: staffId, customerId: customer?.id)
            payments = try await checkout.payments(orderId: orderId)
            lastFailure = nil
        } catch {
            lastFailure = .repository(String(describing: error))
        }
    }

    private func canRecordPayment(method: PaymentMethodDB, amount: Money) -> Bool {
        guard amount.cents > 0 else { return false }
        guard amount <= outstanding else {
            lastFailure = .overpayment(method: method, amount: amount, outstanding: outstanding)
            return false
        }
        return true
    }

    private func mapFailure(
        _ error: any Error,
        fallback: (String) -> CheckoutFailure
    ) -> CheckoutFailure {
        if let failure = error as? CheckoutFailure { return failure }
        if let checkout = error as? CheckoutError { return .checkout(checkout) }
        if let fiscal = error as? FiscalReceiptValidationError { return .fiscal(fiscal) }
        if let input = error as? CheckoutInputError { return .validation(input) }
        if let hardware = error as? HardwareError { return .hardware(hardware.displayMessage) }
        return fallback(String(describing: error))
    }
}

public enum CheckoutError: Error, Equatable, Sendable {
    /// Si è chiesto di battere lo scontrino con del dovuto ancora scoperto.
    case notFullyPaid(missing: Money)
    /// Si è chiesto di sospendere senza aver agganciato un cliente: il debito
    /// dev'essere di qualcuno, o non è un debito.
    case noCustomer
    /// Non c'è niente da sospendere: il conto è già saldato.
    case nothingToSuspend
}
