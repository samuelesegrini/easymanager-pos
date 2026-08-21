import Foundation
import Testing
import EMCore
import EMHardwareKit
@testable import EMCheckout

/// Regressioni su tre difetti che costavano denaro o bloccavano il conto.
///
/// Tutti e tre passavano inosservati perché i doppi di test esistenti non
/// sospendono mai: sul MainActor, senza punti di sospensione, ogni operazione è
/// atomica e la finestra di corsa non esiste. `SuspendingCheckoutStore` la
/// riapre di proposito.
@MainActor
struct CheckoutRegressionTests {
    @Test("Un conto gia' saldato non si batte una seconda volta")
    func settlingTwiceEmitsOnlyOneFiscalDocument() async throws {
        let store = SuspendingCheckoutStore()
        let fiscal = CountingFiscalDevice()
        let model = store.makeModel(fiscal: fiscal)

        await model.load()
        _ = await model.takeCash(model.outstanding)
        _ = try await model.settle()

        #expect(fiscal.receipts.count == 1)
        #expect(!model.capabilities.canSettle)
        #expect(model.settlementReadiness.issues.contains(.alreadyFiscalized(.scontrino)))

        await #expect(throws: CheckoutFailure.checkout(.alreadyFiscalized(.scontrino))) {
            try await model.settle()
        }
        #expect(fiscal.receipts.count == 1)
    }

    @Test("Un modello ricostruito su un ordine gia' chiuso non lo ribatte")
    func reloadedModelRefusesToSettleAnAlreadyFiscalizedOrder() async throws {
        let store = SuspendingCheckoutStore()
        let fiscal = CountingFiscalDevice()
        let primo = store.makeModel(fiscal: fiscal)
        await primo.load()
        _ = await primo.takeCash(primo.outstanding)
        _ = try await primo.settle()

        // Il cassiere riapre lo stesso ordine: modello nuovo, nessuna memoria
        // dell'emissione precedente. La verita' sta nel registro documenti.
        let secondo = store.makeModel(fiscal: fiscal)
        await secondo.load()

        #expect(secondo.lastFiscalEmission == nil)
        #expect(!secondo.capabilities.canSettle)
        await #expect(throws: CheckoutFailure.checkout(.alreadyFiscalized(.scontrino))) {
            try await secondo.settle()
        }
        #expect(fiscal.receipts.count == 1)
    }

    @Test("Due incassi concorrenti non sfondano il conto")
    func concurrentPaymentsCannotOverpay() async throws {
        let store = SuspendingCheckoutStore()
        let model = store.makeModel(fiscal: CountingFiscalDevice())
        await model.load()
        let dovuto = model.outstanding

        async let primo = model.takeRemainingCash()
        async let secondo = model.takeRemainingCash()
        let esiti = await [primo, secondo]

        let incassato = model.payments.reduce(0) { $0 + $1.amountCents }
        #expect(incassato == dovuto.cents)
        #expect(model.outstanding == .zero)
        #expect(esiti.contains(.failed(.operationAlreadyInProgress(.recordPayment(.contanti)))))
        // E il conto resta chiudibile: e' questo che il sovrapagamento rompeva.
        #expect(model.capabilities.canSettle)
    }

    @Test("Un incasso non passa mentre il POS sta ancora leggendo la carta")
    func cashCannotSlipInWhileTheTerminalIsBusy() async throws {
        let store = SuspendingCheckoutStore()
        let model = store.makeModel(fiscal: CountingFiscalDevice(), terminal: SlowPaymentDevice())
        await model.load()
        let dovuto = model.outstanding

        async let elettronico = model.takeRemainingElectronic()
        async let contanti = model.takeRemainingCash()
        _ = await (elettronico, contanti)

        #expect(model.payments.reduce(0) { $0 + $1.amountCents } == dovuto.cents)
    }

    @Test("Una percentuale assurda da' un preventivo assurdo, non un crash")
    func percentageQuotesSaturateInsteadOfTrapping() {
        let base = Money(cents: 5_000)
        #expect(checkoutTipQuote(baseTotal: base, percentage: 10).tip == Money(cents: 500))
        #expect(checkoutTipQuote(baseTotal: base, percentage: -5).tip == .zero)
        // Prima questa riga faceva terminare il processo.
        #expect(checkoutTipQuote(baseTotal: base, percentage: .max).tip.cents > 0)
        #expect(checkoutDiscountQuote(baseTotal: base, percentage: .max).discountedTotal == .zero)
    }

    @Test("Il saldo di un sospeso senza scontrino da richiamare si ferma prima della RT")
    func settlingASuspendedBillWithoutItsOriginalDocumentStopsBeforeThePrinter() async throws {
        let store = SuspendingCheckoutStore(suspended: true)   // ordine chiuso e intestato...
        store.fiscalDocuments = []                             // ...ma il registro non ha lo scontrino
        let fiscal = CountingFiscalDevice()
        let model = store.makeModel(fiscal: fiscal)

        await model.load()
        _ = await model.takeCash(model.outstanding)

        await #expect(throws: CheckoutFailure.checkout(.missingOriginalFiscalDocument)) {
            try await model.settle()
        }
        #expect(fiscal.receipts.isEmpty, "nessun documento deve uscire dalla RT")
    }
}
