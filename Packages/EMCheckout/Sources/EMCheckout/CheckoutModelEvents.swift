internal import EMMoney

extension CheckoutModel {
    func pendingFiscalReconciliationFailure() -> CheckoutFailure? {
        guard let lastFiscalEmission, lastFiscalEmission.needsReconciliation else { return nil }
        return .checkout(.needsReconciliation(lastFiscalEmission))
    }

    func pendingTerminalFailure() -> CheckoutFailure? {
        pendingTerminalPayment.map { .terminalPaymentPending($0) }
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
        if let data = error as? CheckoutDataFailure {
            if data.mutationDisposition == .mayHaveCommitted {
                return .mutationOutcomeUncertain(data.diagnosticDetail)
            }
            if data == .paymentTerminalBusy { return .paymentTerminalBusy }
            return fallback(data.diagnosticDetail ?? String(describing: data))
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

    /// Dichiara una fase transitoria: caricamento, emissione, o un errore.
    func updatePhase(_ newPhase: CheckoutPhase) {
        transientPhase = newPhase
        announcePhaseIfChanged()
    }

    /// Toglie la fase transitoria: da qui la fase torna a essere quella del conto.
    func clearTransientPhase() {
        transientPhase = nil
    }

    func publish(_ event: CheckoutEvent) {
        // Ogni operazione comincia annunciandosi, ed è lì che la fase di quella
        // precedente smette di valere. Nessun chiamante deve ricordarsene.
        if case .operationStarted = event { transientPhase = nil }
        append(event)
        if case .operationStarted = event { return }
        announcePhaseIfChanged()
    }

    private func announcePhaseIfChanged() {
        let current = phase
        guard current != announcedPhase else { return }
        announcedPhase = current
        append(.phaseChanged(current))
    }

    private func append(_ event: CheckoutEvent) {
        eventLog.append(event)
        let excess = eventLog.count - configuration.maximumEventLogCount
        if excess > 0 {
            eventLog.removeFirst(excess)
        }
    }
}
