import Foundation
import Testing
import EMCoreDomain
import EMFiscalIT
import EMMoney
@testable import EMCheckout

/// Il rituale intorno a un'operazione di cassa — annuncio, lock, blocchi,
/// effetto, rilettura, fase, evento, fallimento tradotto — era ritrascritto a
/// ogni chiamante, e quattro posti lo scrivevano diverso. Questi test fissano le
/// parti che qualcuno si era dimenticato.
@MainActor
@Suite("Il rituale delle operazioni")
struct CheckoutRunnerTests {
    private var pendingEmission: FiscalEmissionResult {
        FiscalEmissionResult(
            kind: .scontrino, orderId: nil, parentDocumentId: nil,
            documentNumber: "DOC-1", total: Money(cents: 100),
            transmissionStatus: .ok, transmissionDetail: nil, rawResponse: nil,
            stampedOrder: false, recordedDocumentId: nil,
            registryFailureMessage: "registro non raggiungibile"
        )
    }

    /// `recordTip` saltava la guardia di riconciliazione. Una mancia registrata
    /// mentre la RT ha stampato un documento che il registro non conosce scrive
    /// su un conto di cui non si sa lo stato.
    @Test("Una mancia non si registra mentre una riconciliazione è pendente")
    func tipIsRefusedWhileReconciliationIsPending() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        let emission = pendingEmission
        model.lastFiscalEmission = emission

        guard case .failed(let failure) = await model.recordTip(Money(cents: 500)) else {
            Issue.record("la mancia doveva essere rifiutata")
            return
        }
        #expect(failure == .checkout(.needsReconciliation(emission)))
        #expect(store.mancia == 0, "niente è stato scritto")
    }

    /// `attachCard` non prendeva il lock. La lettura della tessera è un'attesa
    /// di rete, e il cliente che aggancia è quello che un riscatto punti userebbe.
    @Test("La tessera non si aggancia mentre un'altra operazione muove denaro")
    func attachingACardRespectsTheMoneyLock() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        model.operationInProgress = .recordPayment(.contanti)

        let agganciata = await model.attachCard("TESSERA-1")

        #expect(!agganciata)
        #expect(model.lastFailure == .operationAlreadyInProgress(.recordPayment(.contanti)))
    }

    /// Agganciare un nominativo non tocca il residuo: metterlo in coda dietro un
    /// incasso non proteggerebbe niente, e bloccherebbe un gesto innocuo.
    @Test("Agganciare un cliente non chiede il lock del denaro")
    func attachingACustomerDoesNotNeedTheMoneyLock() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        model.operationInProgress = .recordPayment(.contanti)

        await model.attachCustomer(CustomerPoints.previewList.first)

        #expect(model.customer != nil)
    }

    /// Un effetto che cade non deve lasciare il lock preso: la cassa resterebbe
    /// muta per il resto del turno.
    @Test("Un'operazione fallita rilascia il lock")
    func aFailedOperationReleasesTheLock() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()

        _ = await model.recordTip(.zero)
        #expect(model.operationInProgress == nil)

        // E la successiva passa, invece di trovare la porta chiusa.
        guard case .succeeded = await model.recordTip(Money(cents: 200)) else {
            Issue.record("la mancia successiva doveva passare")
            return
        }
    }

    /// Il fallimento che conta, quando la RT ha già stampato, è la
    /// riconciliazione — non il passo caduto dopo, che si può riprovare.
    @Test("Con una riconciliazione pendente il fallimento la nomina")
    func aPendingReconciliationNamesItselfInTheFailure() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        model.lastFiscalEmission = pendingEmission

        _ = await model.applyDiscount(Money(cents: 100))

        #expect(model.phase == .needsReconciliation(pendingEmission))
    }
}

/// I blocchi valgono anche quando l'operazione parte, non solo quando accende
/// un pulsante. Gli incassi non li chiedevano alla tabella: la chiedevano solo
/// le capability, quindi le due risposte potevano divergere dove si muove
/// denaro.
@MainActor
@Suite("I blocchi valgono anche all'operazione")
struct BlockersAtOperationTests {
    @Test("Un incasso su un conto coperto è rifiutato con il proprio motivo")
    func aPaymentOnACoveredBillIsRefused() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        _ = await model.takeCash(model.outstanding)
        #expect(model.outstanding == .zero)

        guard case .failed(let failure) = await model.takeCash(Money(cents: 100)) else {
            Issue.record("un conto coperto non incassa altro")
            return
        }
        #expect(failure == .checkout(.noOutstandingAmount))
        #expect(!model.capabilities.canTakeCash, "e il pulsante era già spento")
    }

    /// La proprietà che la tabella esiste per garantire: se la capability dice
    /// no, l'operazione dice no per lo **stesso** motivo.
    @Test("Il pulsante spento e il rifiuto danno la stessa causa")
    func theDisabledButtonAndTheRefusalAgree() async {
        let store = StoreConRettifiche()
        let model = store.makeModel()
        await model.load()
        _ = await model.takeCash(model.outstanding)

        let blocco = model.firstBlocker(for: .recordPayment(.contanti))
        guard case .failed(let failure) = await model.takeCash(Money(cents: 50)) else {
            Issue.record("doveva rifiutare")
            return
        }
        #expect(blocco?.checkoutFailure == failure)
    }
}
