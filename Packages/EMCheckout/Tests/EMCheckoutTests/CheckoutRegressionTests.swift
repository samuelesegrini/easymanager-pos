import Foundation
import Testing
import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
import EMMoney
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

/// Regressioni sull'audit avversariale del 21 agosto 2026 (§A1).
@MainActor
struct RiscattoPuntiRegressionTests {
    /// Il difetto originale: `redeem` scalava i punti con una chiamata e
    /// registrava lo sconto con un'altra. Caduta la rete fra le due, il cliente
    /// restava senza punti e il conto senza sconto — e siccome il residuo non si
    /// muoveva, nessuna quadratura di cassa lo mostrava. Peggio: l'errore
    /// sembrava un guasto transitorio, quindi il cassiere riprovava, e ogni
    /// tentativo bruciava altri punti.
    @Test("Un riscatto fallito non lascia il cliente senza punti")
    func failedRedemptionLeavesThePointsBalanceIntact() async throws {
        let store = RegistroPuntiStore()
        store.accreditaPuntiIniziali(100)
        let model = store.makeModel()
        await model.load()
        await model.attachCustomer(try await store.byId(store.clienteId))

        let residuoPrima = model.outstanding
        store.laTransazioneFallisce = true

        let esito = await model.redeem(points: 50)

        guard case .failed = esito else {
            Issue.record("il riscatto doveva fallire")
            return
        }
        #expect(store.puntiCliente == 100, "i punti non si scalano se lo sconto non arriva")
        #expect(model.outstanding == residuoPrima)
        #expect(store.payments.isEmpty)

        // E riprovare è sicuro: non c'è uno stato intermedio da cui recuperare.
        _ = await model.redeem(points: 50)
        #expect(store.puntiCliente == 100, "nemmeno il retry erode il saldo")
        #expect(store.chiamateRiscatto == 2)

        // Al cassiere non arriva il nome di un tipo Swift (§A2).
        let messaggio = try #require(model.lastError)
        #expect(!messaggio.contains("ReteCaduta"))
    }

    @Test("Un riscatto riuscito scala i punti e sconta il conto insieme")
    func successfulRedemptionMovesBothSides() async throws {
        let store = RegistroPuntiStore()
        store.accreditaPuntiIniziali(100)
        let model = store.makeModel()
        await model.load()
        await model.attachCustomer(try await store.byId(store.clienteId))

        let residuoPrima = model.outstanding
        let esito = await model.redeem(points: 50)

        guard case .succeeded = esito else {
            Issue.record("il riscatto doveva riuscire")
            return
        }
        let sconto = 50 * LoyaltySettings.standard.pointValueCents
        #expect(store.puntiCliente == 50)
        #expect(model.outstanding == Money(cents: residuoPrima.cents - sconto))
        #expect(model.payments.count == 1)
        #expect(model.payments.first?.method == .altro)
        // Una chiamata sola: se qui ne comparissero due, i due passi sarebbero
        // tornati separabili e la finestra si sarebbe riaperta.
        #expect(store.chiamateRiscatto == 1)
        #expect(model.customer?.punti == 50, "il saldo mostrato in cassa è quello aggiornato")
    }
}
