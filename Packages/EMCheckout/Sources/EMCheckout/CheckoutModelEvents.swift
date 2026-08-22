internal import EMCore
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

extension CheckoutModel {
    func localCheckoutBlockedFailure() -> CheckoutFailure? {
        allowsLocalCheckoutActions ? nil : .sessionLocked(sessionLockStatus)
    }

    func pendingFiscalReconciliationFailure() -> CheckoutFailure? {
        guard let lastFiscalEmission, lastFiscalEmission.needsReconciliation else { return nil }
        return .checkout(.needsReconciliation(lastFiscalEmission))
    }

    /// Prende il lock delle operazioni che muovono denaro.
    ///
    /// Va preso **prima** di quotare l'importo e tenuto per tutta l'attesa — rete
    /// o terminale — perché è proprio quella finestra che un secondo incasso
    /// userebbe per registrare due volte lo stesso residuo.
    func beginExclusiveOperation(_ operation: CheckoutOperation) throws(CheckoutFailure) {
        if let operationInProgress {
            throw .operationAlreadyInProgress(operationInProgress)
        }
        operationInProgress = operation
    }

    func mapFailure(
        _ error: any Error,
        fallback: (String) -> CheckoutFailure
    ) -> CheckoutFailure {
        if let failure = error as? CheckoutFailure { return failure }
        if let checkout = error as? CheckoutError { return .checkout(checkout) }
        if let fiscal = error as? FiscalReceiptValidationError { return .fiscal(fiscal) }
        if let input = error as? CheckoutInputError { return .validation(input) }
        if let hardware = error as? HardwareIssue { return .hardware(hardware.displayMessage) }
        if let core = error as? EMCoreError {
            switch core {
            case .cancelled(.mayHaveCommitted):
                return .mutationOutcomeUncertain("cancelled")
            case .connectivity(let detail) where detail.disposition == .mayHaveCommitted:
                return .mutationOutcomeUncertain(detail.diagnosticCode ?? "connectivity")
            default:
                break
            }
        }
        return fallback(String(describing: error))
    }

    func fail(_ operation: CheckoutOperation, with failure: CheckoutFailure) {
        lastFailure = failure
        lastChangeDue = .zero
        if case .checkout(.needsReconciliation(let emission)) = failure {
            publish(.reconciliationRequired(emission))
            updatePhase(.needsReconciliation(emission))
        } else {
            updatePhase(.failed(failure))
        }
        publish(.operationFailed(operation: operation, failure: failure))
    }

    func updatePhase(_ newPhase: CheckoutPhase) {
        guard phase != newPhase else { return }
        phase = newPhase
        publish(.phaseChanged(newPhase))
    }

    func publish(_ event: CheckoutEvent) {
        eventLog.append(event)
        let excess = eventLog.count - configuration.maximumEventLogCount
        if excess > 0 {
            eventLog.removeFirst(excess)
        }
    }
}
