import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMHardwareKitTesting
import EMFiscalITTesting
import EMFiscalIT
import EMMoney
@testable import EMCheckout

/// Store che modella le rettifiche come il database: lo sconto abbatte il dovuto,
/// la mancia vive accanto al conto e **non** entra fra i pagamenti.
@MainActor
final class StoreConRettifiche:
    CheckoutOrderDataStore, CheckoutCashierAdjustmentDataStore, CheckoutLoyaltyDataStore {

    private(set) var payments: [Payment] = []
    private(set) var scontoCents = 0
    private(set) var mancieCents: [Int] = []
    private(set) var motivazioni: [String?] = []
    private let orderId = CheckoutFixtures.orderId

    /// Il totale mance, che non deve mai comparire fra i pagamenti dell'ordine.
    var mancia: Int { mancieCents.reduce(0, +) }

    func makeModel(staffId: UUID? = nil) -> CheckoutModel {
        CheckoutModel(
            orderId: orderId, staffId: staffId, orders: self, checkout: self,
            loyalty: self, fiscal: MockFiscalDevice(), terminal: nil
        )
    }

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        await Task.yield()
        return CheckoutBillData(
            order: Order(
                id: orderId, tableId: nil, channel: .sala, covers: 0,
                status: .aperto, openedAt: Date(timeIntervalSince1970: 0),
                discountCents: scontoCents, tipCents: mancia
            ),
            lines: [
                CheckoutFixtures.orderLine(
                    "Risotto", cents: 1_500, quantity: 2,
                    vatRate: 10.00, orderId: orderID
                ),
                CheckoutFixtures.orderLine(
                    "Vino", cents: 1_000, quantity: 1,
                    vatRate: 22.00, orderId: orderID
                ),
            ]
        )
    }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] {
        await Task.yield()
        return payments
    }

    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID {
        let orderId = payment.orderID
        let method = payment.method
        let amountCents = payment.amount.cents
        let posReference = payment.posReference
        let fiscalDocument = payment.fiscalDocument
        let staffId = payment.staffID
        let customerId = payment.customerID
        await Task.yield()
        let id = UUID()
        payments.append(Payment(
            id: id, orderId: orderId, method: method, amountCents: amountCents,
            posReference: posReference, fiscalDocument: fiscalDocument,
            customerId: customerId, staffId: staffId, createdAt: Date(timeIntervalSince1970: 1)
        ))
        return id
    }

    func applyDiscount(orderId: UUID, discountCents: Int, staffId: UUID?, reason: String?) async throws(CheckoutDataFailure) {
        await Task.yield()
        scontoCents = discountCents
        motivazioni.append(reason)
    }

    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(CheckoutDataFailure) {
        await Task.yield()
        mancieCents.append(amountCents)
    }

    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {}
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}
    func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID { UUID() }
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument] { [] }
    func byCard(_ code: String) async throws(CheckoutDataFailure) -> CustomerPoints? { nil }
    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> CustomerPoints? { nil }
    func settings() async throws(CheckoutDataFailure) -> LoyaltySettings { .standard }
    func redeemAsPayment(customerId: UUID, orderId: UUID, points: Int, staffId: UUID?) async throws(CheckoutDataFailure) -> Int { 0 }
}

@MainActor
@Suite("Sconto e mancia")
struct CheckoutAdjustmentTests {
    @Test("Lo sconto abbassa il residuo e lascia intatto l'imponibile")
    func discountReducesWhatIsOwed() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        #expect(model.outstanding == Money(cents: 4_000))

        let esito = await model.applyDiscount(Money(cents: 400), reason: "cliente storico")
        guard case .succeeded = esito else {
            Issue.record("lo sconto doveva passare: \(esito)")
            return
        }
        #expect(model.bill.grossTotal == Money(cents: 4_000), "l'imponibile non cambia")
        #expect(model.bill.total == Money(cents: 3_600))
        #expect(model.outstanding == Money(cents: 3_600))
        #expect(store.motivazioni == ["cliente storico"])
    }

    @Test("Lo sconto oltre il tetto della postazione viene rifiutato")
    func discountAboveTheStationCapIsRejected() async throws {
        let store = StoreConRettifiche()
        let model = CheckoutModel(
            orderId: CheckoutFixtures.orderId, staffId: nil, orders: store, checkout: store,
            loyalty: store, fiscal: MockFiscalDevice(), terminal: nil,
            configuration: CheckoutConfiguration(maximumDiscountPercentage: 10)
        )
        await model.load()
        // Tetto al 10% di 40,00 = 4,00.
        #expect(model.maximumApplicableDiscount == Money(cents: 400))

        let esito = await model.applyDiscount(Money(cents: 500))
        guard case .failed(let failure) = esito else {
            Issue.record("uno sconto oltre il tetto non deve passare")
            return
        }
        #expect(failure == .invalidDiscount(amount: Money(cents: 500), maximum: Money(cents: 400)))
        #expect(store.scontoCents == 0, "il database non e' stato toccato")
    }

    @Test("Lo sconto non puo' scendere sotto quanto e' gia' stato incassato")
    func discountCannotGoBelowWhatIsAlreadyCollected() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        _ = await model.takeCash(Money(cents: 3_800))

        // Scontare 4,00 lascerebbe un dovuto di 36,00 contro 38,00 incassati.
        let esito = await model.applyDiscount(Money(cents: 400))
        guard case .failed(let failure) = esito else {
            Issue.record("non si sconta sotto l'incassato")
            return
        }
        #expect(failure == .discountBelowAmountPaid(paid: Money(cents: 3_800)))
    }

    /// L'invariante fiscale della mancia: non e' un incasso del conto.
    @Test("La mancia non tocca il residuo e non entra fra i pagamenti")
    func tipTouchesNeitherOutstandingNorPayments() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        let residuoPrima = model.outstanding

        let esito = await model.recordTip(Money(cents: 500))
        guard case .succeeded = esito else {
            Issue.record("la mancia doveva passare: \(esito)")
            return
        }
        #expect(store.mancia == 500)
        #expect(model.outstanding == residuoPrima, "la mancia non paga il conto")
        #expect(model.payments.isEmpty, "la mancia non e' un pagamento dell'ordine")
        #expect(store.payments.isEmpty)
    }

    /// Il documento battuto dopo una mancia non la contiene: se la contenesse,
    /// i pagamenti non pareggerebbero e la RT rifiuterebbe l'emissione.
    @Test("Il documento fiscale ignora la mancia e rispetta lo sconto")
    func fiscalReceiptIgnoresTheTipAndHonoursTheDiscount() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        _ = await model.applyDiscount(Money(cents: 400))
        _ = await model.recordTip(Money(cents: 1_000))
        _ = await model.takeCash(model.outstanding)

        let emissione = try await model.settle()
        #expect(emissione.total == Money(cents: 3_600), "battuto il dovuto scontato, senza mancia")
        #expect(store.mancia == 1_000, "la mancia resta registrata accanto al conto")
    }

    @Test("Una mancia non positiva non si registra")
    func nonPositiveTipIsRejected() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        guard case .failed(let failure) = await model.recordTip(.zero) else {
            Issue.record("una mancia a zero non si registra")
            return
        }
        #expect(failure == .invalidTip(amount: .zero))
    }

    @Test("Uno store senza rettifiche lo dice invece di fallire in silenzio")
    func storesWithoutAdjustmentsSaySo() async throws {
        let store = SuspendingCheckoutStore()
        let model = store.makeModel(fiscal: MockFiscalDevice())
        await model.load()
        #expect(!model.supportsCashierAdjustments)

        guard case .failed(let failure) = await model.applyDiscount(Money(cents: 100)) else {
            Issue.record("senza store di rettifiche lo sconto non passa")
            return
        }
        #expect(failure == .cashierAdjustmentsUnsupported)
    }

    @Test("Dopo l'emissione lo sconto non si tocca piu'")
    func discountIsRefusedAfterFiscalEmission() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        _ = await model.takeCash(model.outstanding)
        _ = try await model.settle()

        guard case .failed(let failure) = await model.applyDiscount(Money(cents: 100)) else {
            Issue.record("l'imponibile di un documento gia' battuto non si cambia")
            return
        }
        #expect(failure == .checkout(.alreadyFiscalized(.scontrino)))
    }
}

/// La fase si deriva dal conto, e nessuna operazione può dimenticarsi di
/// aggiornarla: era una proprietà memorizzata che otto chiamanti riscrivevano a
/// mano, e `recordTip` non era fra loro.
@MainActor
@Suite("Fase derivata")
struct DerivedPhaseTests {
    @Test("Una mancia riuscita non lascia la cassa nella fase di errore")
    func aSuccessfulTipLeavesTheFailedPhaseBehind() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()

        // Un rifiuto qualunque porta la cassa in `.failed`.
        guard case .failed = await model.recordTip(.zero) else {
            Issue.record("una mancia a zero non si registra")
            return
        }
        #expect(model.phase == .failed(.invalidTip(amount: .zero)))

        // La mancia buona che segue racconta di nuovo lo stato del conto.
        guard case .succeeded = await model.recordTip(Money(cents: 500)) else {
            Issue.record("la mancia doveva passare")
            return
        }
        #expect(model.phase != .failed(.invalidTip(amount: .zero)))
        #expect(model.phase == checkoutPhase(for: model.session))
    }

    @Test("Ogni operazione riuscita riporta la fase sul conto")
    func everySuccessfulOperationRestoresTheBillPhase() async throws {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()

        _ = await model.recordTip(.zero)
        #expect(model.phase == .failed(.invalidTip(amount: .zero)))

        _ = await model.takeCash(Money(cents: 100))
        #expect(model.phase == checkoutPhase(for: model.session))
        #expect(model.phase == .partiallyPaid(outstanding: model.outstanding))
    }
}

/// Uno store che si conforma al protocollo delle rettifiche ma non le dichiara.
/// Esiste per fissare quale delle due cose comanda.
private struct StoreCheNonDichiara: CheckoutOrderDataStore, CheckoutCashierAdjustmentDataStore {
    var storeCapabilities: CheckoutStoreCapabilities { .none }

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        CheckoutBillData(
            order: Order(
                id: orderID, tableId: nil, channel: .sala, covers: 0,
                status: .aperto, openedAt: Date(timeIntervalSince1970: 0)
            ),
            lines: []
        )
    }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [Payment] { [] }
    func recordPayment(
        _ payment: CheckoutPaymentIntake
    ) async throws(CheckoutDataFailure) -> UUID { UUID() }
    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {}
    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {}
    func recordFiscalDocument(
        _ record: CheckoutFiscalRecord
    ) async throws(CheckoutDataFailure) -> UUID { UUID() }
    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [FiscalDocument] { [] }
    func applyDiscount(
        orderId: UUID, discountCents: Int, staffId: UUID?, reason: String?
    ) async throws(CheckoutDataFailure) {}
    func recordTip(
        orderId: UUID, amountCents: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) {}
}

@MainActor
@Suite("Capability dichiarate")
struct DeclaredCapabilityTests {
    /// La dichiarazione comanda sulla conformità. Era una domanda che il
    /// modello poneva con un `as?`: chi scriveva un adapter scopriva la
    /// risposta vedendo un pulsante spento, e non poteva dirla.
    @Test("Uno store che non dichiara le rettifiche non le offre")
    func conformingWithoutDeclaringGrantsNothing() async {
        let store = StoreCheNonDichiara()
        let model = CheckoutModel(
            orderId: UUID(), staffId: nil,
            orders: store, checkout: store, loyalty: SuspendingCheckoutStore(),
            fiscal: MockFiscalDevice(), terminal: nil
        )
        await model.load()

        #expect(!model.supportsCashierAdjustments)
        guard case .failed(let failure) = await model.recordTip(Money(cents: 100)) else {
            Issue.record("senza dichiarazione la mancia non si registra")
            return
        }
        #expect(failure == .cashierAdjustmentsUnsupported)
    }
}
