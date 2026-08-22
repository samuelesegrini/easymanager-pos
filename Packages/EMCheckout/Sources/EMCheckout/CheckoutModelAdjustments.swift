internal import Foundation
import EMHardwareKit
import EMFiscalIT
public import EMMoney

public extension CheckoutModel {
    /// Indica se questa cassa può applicare sconti e registrare mance.
    ///
    /// Dipende dallo store: le rettifiche sono una capability opzionale, come
    /// l'annullo dei pagamenti.
    var supportsCashierAdjustments: Bool {
        checkout is any CheckoutCashierAdjustmentDataStore
    }

    /// Lo sconto massimo applicabile adesso, secondo il tetto di configurazione.
    ///
    /// Si calcola sull'**imponibile** — righe più coperto, prima dello sconto —
    /// altrimenti applicare due volte il 20% permetterebbe di scendere sotto il
    /// tetto scontando lo scontato.
    var maximumApplicableDiscount: Money {
        percentageOfMoney(bill.grossTotal, percent: configuration.maximumDiscountPercentage)
    }

    /// Applica uno sconto manuale all'intero conto; `.zero` lo rimuove.
    ///
    /// Lo sconto è un **minor corrispettivo**: abbatte l'imponibile, quindi
    /// l'IVA, quindi finisce sul documento commerciale — ripartito fra i reparti
    /// in proporzione a quanto ciascuno pesa sul conto. Non è un giroconto
    /// interno e non si può fare "solo in cassa": è il server a decidere quando
    /// il conto è coperto, e uno sconto che lui non conosce lascia l'ordine
    /// aperto per sempre.
    ///
    /// Si applica solo prima dell'emissione: dopo, l'imponibile è quello di un
    /// documento già uscito dalla RT e si corregge con un reso.
    /// - Parameters:
    ///   - amount: Lo sconto da applicare, `.zero` per toglierlo.
    ///   - reason: La motivazione da conservare accanto al conto.
    @discardableResult
    func applyDiscount(_ amount: Money, reason: String? = nil) async -> CheckoutActionResult {
        publish(.operationStarted(.applyDiscount))
        guard let adjustments = checkout as? any CheckoutCashierAdjustmentDataStore else {
            let failure = CheckoutFailure.cashierAdjustmentsUnsupported
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
        do {
            try beginExclusiveOperation(.applyDiscount)
        } catch {
            fail(.applyDiscount, with: error)
            return .failed(error)
        }
        defer { operationInProgress = nil }

        if let failure = localCheckoutBlockedFailure() ?? pendingFiscalReconciliationFailure() {
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
        // Dopo l'emissione l'imponibile è quello di un documento già battuto.
        guard !session.isSettlementFiscalized, !session.isSaleFiscalized else {
            let failure = CheckoutFailure.checkout(.alreadyFiscalized(session.settlementFiscalKind))
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
        guard amount >= .zero else {
            let failure = CheckoutFailure.invalidDiscount(amount: amount, maximum: maximumApplicableDiscount)
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
        let massimo = maximumApplicableDiscount
        guard amount <= massimo else {
            let failure = CheckoutFailure.invalidDiscount(amount: amount, maximum: massimo)
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
        // Scontare sotto l'incassato lascerebbe un credito verso il cliente che
        // nessuna schermata sa mostrare e nessun documento sa rappresentare.
        let incassato = subtractMoney(bill.grossTotal, outstanding)
        guard subtractMoney(bill.grossTotal, amount) >= incassato else {
            let failure = CheckoutFailure.discountBelowAmountPaid(paid: incassato)
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }

        do {
            try await adjustments.applyDiscount(
                orderId: orderId,
                discountCents: amount.cents,
                staffId: staffId,
                reason: reason
            )
            try await readSessionState()
            lastFailure = nil
            updatePhase(checkoutPhase(for: session, lastFiscalEmission: lastFiscalEmission))
            publish(.discountApplied(amount, session: session))
            return .succeeded(session)
        } catch {
            let failure = mapFailure(error, fallback: CheckoutFailure.repository)
            fail(.applyDiscount, with: failure)
            return .failed(failure)
        }
    }

    /// Registra una mancia lasciata dal cliente.
    ///
    /// La mancia **non è un corrispettivo**: non è il prezzo di nulla, è una
    /// liberalità verso il personale. Non entra nell'imponibile, non genera IVA,
    /// non compare sul documento commerciale e non tocca il residuo del conto —
    /// che resta quello di prima, perché una mancia non paga il pranzo.
    ///
    /// È però reddito di chi la riceve, ed è per questo che viene attribuita a
    /// una persona e non lasciata come totale anonimo: la distribuzione (al
    /// cameriere del conto o divisa fra il personale) la decide il titolare, e
    /// viene congelata al momento dell'incasso.
    ///
    /// Su carta si incassa conto + mancia in un'unica transazione, ma alla RT va
    /// solo il conto: è il chiamante a chiedere al POS il totale comprensivo, e
    /// questo metodo a registrare la sola parte che al fisco non deve arrivare.
    /// - Parameter amount: La mancia lasciata dal cliente.
    @discardableResult
    func recordTip(_ amount: Money) async -> CheckoutActionResult {
        publish(.operationStarted(.recordTip))
        guard let adjustments = checkout as? any CheckoutCashierAdjustmentDataStore else {
            let failure = CheckoutFailure.cashierAdjustmentsUnsupported
            fail(.recordTip, with: failure)
            return .failed(failure)
        }
        guard amount > .zero else {
            let failure = CheckoutFailure.invalidTip(amount: amount)
            fail(.recordTip, with: failure)
            return .failed(failure)
        }
        do {
            try beginExclusiveOperation(.recordTip)
        } catch {
            fail(.recordTip, with: error)
            return .failed(error)
        }
        defer { operationInProgress = nil }

        if let failure = localCheckoutBlockedFailure() {
            fail(.recordTip, with: failure)
            return .failed(failure)
        }

        do {
            try await adjustments.recordTip(
                orderId: orderId,
                amountCents: amount.cents,
                staffId: staffId
            )
            try await readSessionState()
            lastFailure = nil
            publish(.tipRecorded(amount, session: session))
            return .succeeded(session)
        } catch {
            let failure = mapFailure(error, fallback: CheckoutFailure.repository)
            fail(.recordTip, with: failure)
            return .failed(failure)
        }
    }
}
