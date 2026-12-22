internal import EMMoney
internal import Foundation

// Il pagamento con carta attraverso un terminale collegato.
//
// La regola che tiene insieme il file: **il silenzio non è un rifiuto**. Fra
// l'importo mandato e la risposta letta il cliente può aver pagato, e l'unica
// cosa che la cassa non deve fare è proporre di ripassare la carta.

public extension CheckoutModel {
    /// Chiede al terminale com'è finito il pagamento in sospeso.
    ///
    /// Se il terminale ha approvato in quei minuti l'incasso si registra da sé.
    /// Negli altri casi non decide: ``terminalFinding`` dice cosa ha risposto, e
    /// una persona chiude con ``resolvePendingTerminalPayment(_:)``.
    /// - Returns: `nil` se non c'era niente da verificare.
    @discardableResult
    func verifyPendingTerminalPayment() async -> CheckoutPaymentAuthorization? {
        await finishingEvenIfCancelled { await self.verifyTerminalPayment() }
    }

    /// Sceglie il terminale che riceverà il prossimo importo.
    ///
    /// Un pagamento già in sospeso resta del terminale che l'ha ricevuto.
    func selectTerminal(id: String) {
        guard terminalChoices.contains(where: { $0.id == id }) else { return }
        selectedTerminalID = id
    }

    /// Chiude il pagamento in sospeso con quello che si è visto sul terminale.
    @discardableResult
    func resolvePendingTerminalPayment(
        _ decision: CheckoutTerminalDecision
    ) async -> CheckoutActionResult {
        await finishingEvenIfCancelled { await self.applyTerminalDecision(decision) }
    }
}

extension CheckoutModel {
    func readTerminalChoices() async {
        var choices: [CheckoutTerminalChoice] = []
        for terminal in terminals {
            choices.append(CheckoutTerminalChoice(id: await terminal.terminalID, name: terminal.displayName))
        }
        terminalChoices = choices
        if !choices.contains(where: { $0.id == selectedTerminalID }) {
            selectedTerminalID = choices.first?.id
        }
    }

    func selectedTerminal() async -> (any CheckoutPaymentAuthorizing)? {
        guard let selectedTerminalID else { return terminals.first }
        return await terminal(id: selectedTerminalID)
    }

    private func terminal(id: String) async -> (any CheckoutPaymentAuthorizing)? {
        for terminal in terminals where await terminal.terminalID == id { return terminal }
        return nil
    }

    /// Porta a termine il lavoro anche se la schermata che l'ha chiesto sparisce.
    ///
    /// Il terminale non si ferma perché qualcuno ha chiuso il conto: un'attesa
    /// cancellata a metà salterebbe la registrazione di un addebito avvenuto.
    func finishingEvenIfCancelled<Value: Sendable>(
        _ work: @escaping @MainActor () async -> Value
    ) async -> Value {
        await Task { @MainActor in await work() }.value
    }

    /// Manda l'importo al terminale e ne registra l'esito. Assume il lock preso.
    func authorizeAndRecord(
        _ amount: Money,
        on terminal: any CheckoutPaymentAuthorizing
    ) async -> CheckoutPaymentAuthorization {
        let attempt = CheckoutTerminalAttempt(
            id: UUID(),
            orderID: orderId,
            amount: amount,
            terminalID: await terminal.terminalID,
            startedAt: Date()
        )
        // Prima si scrive e poi si manda: se l'app muore fra le due cose resta un
        // tentativo da verificare, che è meglio di un addebito che nessuno sa.
        if let attempts {
            do {
                try await attempts.beginTerminalAttempt(attempt, staffId: staffId)
            } catch {
                // Al terminale non è arrivato niente, ma la riga può esserci.
                if error.mutationDisposition == .mayHaveCommitted {
                    try? await attempts.closeTerminalAttempt(
                        id: attempt.id, resolution: .notSent(reason: "begin"),
                        staffId: staffId, customerId: nil
                    )
                }
                let failure: CheckoutFailure = error == .paymentTerminalBusy
                    ? .paymentTerminalBusy
                    : mapFailure(error, fallback: CheckoutFailure.repository)
                fail(.electronicPayment, with: failure)
                return .declined(reason: failure.diagnosticDescription)
            }
        }

        do {
            switch try await terminal.authorize(amount) {
            case .approved(let reference):
                return await recordApproval(of: attempt, reference: reference, during: .electronicPayment)
            case .declined(let reason):
                await closeUnpaid(attempt, as: .declined(reason: reason))
                // Un rifiuto arriva come esito, non come errore: senza dirlo il
                // cassiere vedrebbe la schermata immobile e ribatterebbe la carta.
                fail(.electronicPayment, with: .paymentDeclined(reason))
                return .declined(reason: reason)
            case .cancelled:
                await closeUnpaid(attempt, as: .cancelled)
                fail(.electronicPayment, with: .paymentCancelled)
                return .cancelled
            case .uncertain(let reason):
                return await keepPending(attempt, reference: nil, reason: reason)
            }
        } catch let error as CheckoutPaymentNotSent {
            await closeUnpaid(attempt, as: .notSent(reason: error.reason))
            let failure = CheckoutFailure.paymentNotSent(error.reason)
            fail(.electronicPayment, with: failure)
            return .declined(reason: failure.diagnosticDescription)
        } catch {
            // Un errore che non garantisce il mancato invio non lo garantisce.
            return await keepPending(attempt, reference: nil, reason: String(describing: error))
        }
    }

    /// Registra un pagamento approvato, chiudendo il tentativo nello stesso atto
    /// quando lo store lo sa fare.
    ///
    /// Se la registrazione cade il pagamento resta **in sospeso col suo
    /// riferimento**: i soldi sono presi, e la strada è riscrivere, non ribattere.
    func recordApproval(
        of attempt: CheckoutTerminalAttempt,
        reference: String?,
        during operation: CheckoutOperation
    ) async -> CheckoutPaymentAuthorization {
        let result: Result<Void, CheckoutFailure>
        do {
            if let attempts {
                try await attempts.closeTerminalAttempt(
                    id: attempt.id, resolution: .approved(reference: reference),
                    staffId: staffId, customerId: customer?.id
                )
            } else {
                _ = try await checkout.recordPayment(CheckoutPaymentIntake(
                    orderID: orderId, method: .pos, amount: attempt.amount,
                    posReference: reference, staffID: staffId, customerID: customer?.id
                ))
            }
            result = .success(())
        } catch {
            if error == .duplicatePaymentReference {
                // Quell'operazione del POS ha già pagato un altro conto: non è questa.
                terminalFinding = .otherApproved(summary: reference ?? "")
                pendingTerminalPayment = attempt
                fail(operation, with: .terminalPaymentPending(attempt))
                return .uncertain(reason: "duplicate-reference")
            }
            result = .failure(mapFailure(error, fallback: CheckoutFailure.repository))
        }
        if case .failure(let failure) = result {
            let recording = CheckoutFailure.electronicPaymentRecordingFailed(
                reference: reference ?? "", reason: failure.diagnosticDescription
            )
            let pending = attempt.updated(
                reference: reference ?? "", detail: failure.diagnosticDescription
            )
            pendingTerminalPayment = pending
            try? await attempts?.closeTerminalAttempt(
                id: attempt.id,
                resolution: .uncertain(reference: reference, reason: failure.diagnosticDescription),
                staffId: staffId, customerId: nil
            )
            fail(operation, with: recording)
            return .uncertain(reason: recording.diagnosticDescription)
        }

        pendingTerminalPayment = nil
        terminalFinding = nil
        lastFailure = nil
        lastChangeDue = .zero
        do {
            payments = try await checkout.payments(orderId: orderId)
        } catch {
            // L'incasso è registrato: una rilettura caduta non lo disfa.
            publish(.operationFailed(
                operation: .load, failure: mapFailure(error, fallback: CheckoutFailure.repository)
            ))
        }
        publish(.paymentRecorded(method: .pos, amount: attempt.amount, session: session))
        return .approved(reference: reference ?? "")
    }

    private func keepPending(
        _ attempt: CheckoutTerminalAttempt,
        reference: String?,
        reason: String
    ) async -> CheckoutPaymentAuthorization {
        let pending = attempt.updated(reference: reference, detail: reason)
        pendingTerminalPayment = pending
        terminalFinding = nil
        // Se non si scrive, sul server il tentativo resta «in corso»: aperto lo
        // stesso, quindi il conto è fermo comunque.
        try? await attempts?.closeTerminalAttempt(
            id: attempt.id, resolution: .uncertain(reference: reference, reason: reason),
            staffId: staffId, customerId: nil
        )
        fail(.electronicPayment, with: .terminalPaymentPending(pending))
        return .uncertain(reason: reason)
    }

    /// Chiude un tentativo che di certo non ha addebitato niente. Se la scrittura
    /// cade il tentativo resta aperto sul server: lo si tiene in vista, invece di
    /// scoprirlo al prossimo caricamento.
    private func closeUnpaid(
        _ attempt: CheckoutTerminalAttempt,
        as resolution: CheckoutTerminalResolution
    ) async {
        guard let attempts else { return }
        do {
            try await attempts.closeTerminalAttempt(
                id: attempt.id, resolution: resolution, staffId: staffId, customerId: nil
            )
            // Un ricaricamento durante l'attesa può averlo già letto come aperto.
            pendingTerminalPayment = nil
        } catch {
            pendingTerminalPayment = attempt.updated(
                reference: nil, detail: error.diagnosticDetail
            )
        }
    }

    private func verifyTerminalPayment() async -> CheckoutPaymentAuthorization? {
        publish(.operationStarted(.verifyElectronicPayment))
        do {
            try beginExclusiveOperation(.verifyElectronicPayment)
        } catch {
            fail(.verifyElectronicPayment, with: error)
            return nil
        }
        defer { operationInProgress = nil }

        // Un'altra postazione può averlo già chiuso.
        do {
            try await readSessionState()
        } catch {
            fail(.verifyElectronicPayment, with: error)
            return nil
        }
        guard let attempt = pendingTerminalPayment else {
            terminalFinding = nil
            lastFailure = nil
            return nil
        }
        if let reference = attempt.reference {
            return await recordApproval(
                of: attempt, reference: reference.isEmpty ? nil : reference,
                during: .verifyElectronicPayment
            )
        }
        guard let terminal = await terminal(id: attempt.terminalID) else {
            terminalFinding = .unavailable(nil)
            return .uncertain(reason: "terminal-changed")
        }

        let record: CheckoutTerminalRecord?
        do {
            record = try await terminal.lastOperation()
        } catch {
            terminalFinding = .unavailable(String(describing: error))
            return .uncertain(reason: "terminal-unavailable")
        }
        guard let record else {
            terminalFinding = .nothingRecorded
            return .uncertain(reason: "nothing-recorded")
        }
        if case .approved(let reference) = record.authorization {
            if terminalRecordMatches(record, attempt: attempt) {
                return await recordApproval(
                    of: attempt, reference: reference, during: .verifyElectronicPayment
                )
            }
            terminalFinding = .otherApproved(summary: record.summary)
        } else {
            terminalFinding = .lastDeclined(summary: record.summary)
        }
        return .uncertain(reason: record.summary)
    }

    private func applyTerminalDecision(
        _ decision: CheckoutTerminalDecision
    ) async -> CheckoutActionResult {
        publish(.operationStarted(.verifyElectronicPayment))
        do {
            try beginExclusiveOperation(.verifyElectronicPayment)
        } catch {
            fail(.verifyElectronicPayment, with: error)
            return .failed(error)
        }
        defer { operationInProgress = nil }
        guard let attempt = pendingTerminalPayment else { return .succeeded(session) }

        switch decision {
        case .paid(let reference):
            let outcome = await recordApproval(
                of: attempt, reference: reference ?? attempt.reference,
                during: .verifyElectronicPayment
            )
            if case .approved = outcome { return .succeeded(session) }
            return .failed(lastFailure ?? .terminalPaymentPending(attempt))
        case .notPaid:
            do {
                try await attempts?.closeTerminalAttempt(
                    id: attempt.id, resolution: .notPaid, staffId: staffId, customerId: nil
                )
                pendingTerminalPayment = nil
                terminalFinding = nil
                try await readSessionState()
                lastFailure = nil
                publish(.terminalPaymentCleared(attempt))
                return .succeeded(session)
            } catch {
                let failure = mapFailure(error, fallback: CheckoutFailure.repository)
                fail(.verifyElectronicPayment, with: failure)
                return .failed(failure)
            }
        }
    }
}
