internal import Foundation

extension CheckoutModel {
    /// Il rituale che ogni operazione della cassa esegue intorno al proprio
    /// effetto.
    ///
    /// Era ritrascritto a ogni chiamante — `publish(.operationStarted)` ×14,
    /// `beginExclusiveOperation` ×9, la guardia di riconciliazione ×8, la
    /// traduzione del fallimento ×12 — e quattro posti lo scrivevano diverso:
    /// `attachCard` non prendeva il lock, `recordTip` saltava la guardia. Erano
    /// dimenticanze, non scelte, e da fuori non si distinguevano.
    ///
    /// L'operazione fornisce solo il proprio effetto. Il resto — annuncio, lock,
    /// blocchi, rilettura, fase, evento, fallimento tradotto — succede qui.
    ///
    /// - Parameters:
    ///   - operation: L'operazione da annunciare nel log.
    ///   - intent: L'intenzione da valutare contro la tabella dei blocchi. Un
    ///     blocco che sopravvive diventa il ``CheckoutFailure`` corrispondente.
    ///   - exclusive: `true` prende il lock che impedisce a due incassi di
    ///     leggere lo stesso residuo. Solo un'operazione che non muove denaro
    ///     può farne a meno.
    ///   - rereadsSession: `true` rilegge il conto dal server dopo l'effetto.
    ///   - fallback: Come tradurre un errore che non è già un fallimento di
    ///     cassa. Il riscatto punti parla con l'anagrafica, non col conto.
    ///   - effect: Ciò che l'operazione fa davvero.
    func perform<Value>(
        _ operation: CheckoutOperation,
        intent: CheckoutIntent? = nil,
        exclusive: Bool = true,
        rereadsSession: Bool = true,
        fallback: @escaping (String) -> CheckoutFailure = CheckoutFailure.repository,
        effect: () async throws -> Value
    ) async -> Result<Value, CheckoutFailure> {
        publish(.operationStarted(operation))

        // I blocchi valgono prima del lock: rifiutare un gesto impossibile non
        // deve far aspettare chi sta incassando davvero.
        if let intent, let blocker = firstBlocker(for: intent) {
            let failure = blocker.checkoutFailure
            fail(operation, with: failure)
            return .failure(failure)
        }
        if intent == nil,
           let failure = pendingFiscalReconciliationFailure() ?? pendingTerminalFailure() {
            fail(operation, with: failure)
            return .failure(failure)
        }

        if exclusive {
            do {
                try beginExclusiveOperation(operation)
            } catch {
                fail(operation, with: error)
                return .failure(error)
            }
        }
        defer { if exclusive { operationInProgress = nil } }

        do {
            let value = try await effect()
            if rereadsSession {
                try await readSessionState()
            }
            lastFailure = nil
            return .success(value)
        } catch {
            let failure = mapFailure(error, fallback: fallback)
            // Se la RT ha già stampato e il registro locale non lo sa, il
            // fallimento da mostrare è la riconciliazione, non il passo che è
            // caduto dopo: quello si può riprovare, il documento no.
            if !publishReconciliationFailureIfNeeded(operation: operation, failure: failure) {
                fail(operation, with: failure)
            }
            return .failure(failure)
        }
    }

    /// Il primo blocco che impedisce l'intenzione, se ce n'è uno.
    func firstBlocker(for intent: CheckoutIntent) -> CheckoutBlocker? {
        checkoutBlockers(for: intent, in: blockerContext).first
    }

    /// I fatti correnti, per chiedere alla tabella dei blocchi.
    var blockerContext: CheckoutBlockerContext {
        CheckoutBlockerContext(
            session: session,
            redeemablePoints: redeemablePoints,
            scenario: configuration.scenario,
            paymentPolicy: configuration.paymentPolicy,
            lastFiscalEmission: lastFiscalEmission,
            hasFiscalDevice: configuration.hasFiscalDevice,
            receiptCustomer: receiptCustomer
        )
    }
}
