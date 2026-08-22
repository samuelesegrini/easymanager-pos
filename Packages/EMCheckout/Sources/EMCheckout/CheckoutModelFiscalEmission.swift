internal import Foundation
internal import EMCore
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

public extension CheckoutModel {
    /// Batte lo scontrino di tutto il conto, ne timbra il numero sull'incasso e
    /// lo registra nel registro fiscale. Solo a saldo.
    ///
    /// La registrazione **non** è in transazione con la battitura: se l'app
    /// muore fra le due, il documento esiste sulla RT e non nel registro. È il
    /// male minore fra i due possibili — l'ordine inverso creerebbe nel registro
    /// documenti mai usciti dalla stampante, che è peggio. L'incoerenza si vede
    /// (un numero della RT che nel registro manca) e si rimedia da Documenti.
    ///
    /// La registrazione nel registro locale non fa fallire l'operazione: un
    /// registro che non risponde non deve invalidare un incasso già battuto sulla
    /// RT e già saldato. L'incoerenza resta visibile in ``FiscalEmissionResult``.
    @discardableResult
    func settle() async throws(CheckoutFailure) -> FiscalEmissionResult {
        publish(.operationStarted(.settle))
        do {
            try bill.validate()
            if let failure = localCheckoutBlockedFailure() {
                throw failure
            }
            if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
                throw CheckoutFailure.checkout(.pendingFiscalReconciliation(lastFiscalEmission))
            }
            let documentKind = session.settlementFiscalKind
            // Un ordine non riceve due volte lo stesso documento: senza questa
            // guardia un secondo tap sul pulsante di saldo batte un secondo
            // scontrino e l'incasso risulta doppio all'Agenzia.
            guard !session.isSettlementFiscalized else {
                throw CheckoutFailure.checkout(.alreadyFiscalized(documentKind))
            }
            guard outstanding <= .zero else {
                throw CheckoutFailure.checkout(.notFullyPaid(missing: outstanding))
            }
            try beginFiscalEmission(kind: documentKind)
            defer { fiscalEmissionInProgress = nil }
            try beginExclusiveOperation(.settle)
            defer { operationInProgress = nil }
            publish(.fiscalEmissionStarted(documentKind))
            updatePhase(.fiscalEmissionPending(documentKind))

            // Il saldo di un conto sospeso NON è un documento come gli altri: è il
            // secondo atto della stessa operazione, e deve richiamare il primo.
            //
            // Per una cessione di beni basterebbe il documento del giorno della
            // consegna. Per una prestazione di servizi no, e la somministrazione di
            // alimenti e bevande lo è (art. 3 c. 2 n. 4 DPR 633/72): il momento
            // impositivo IVA è il pagamento, quindi alla riscossione va emesso un
            // nuovo documento commerciale che richiama gli estremi del precedente
            // (circolare AdE 3/E del 21/02/2020).
            //
            // Se il richiamo manca ci si ferma: un saldo senza gli estremi del
            // documento originale è un documento che non si può giustificare, e
            // battuto non si torna indietro.
            let richiamato = try originalDocumentForSettlement()
            let receipt = try previewSettlementFiscalReceipt(
                session: session,
                originalDocument: richiamato,
                fiscalProfile: configuration.fiscalProfile
            ).receipt
            let out = try await emitFiscalReceipt(receipt)
            let emission = try await persistFiscalEmission(
                kind: documentKind,
                orderId: orderId, parentDocumentId: richiamato?.id,
                outcome: out,
                total: bill.total
            )
            await finishFiscalEmission(emission, finalPhase: .settled(emission))
            return emission
        } catch {
            let failure = mapFailure(error, fallback: CheckoutFailure.repository)
            if !publishReconciliationFailureIfNeeded(operation: .settle, failure: failure) {
                fail(.settle, with: failure)
            }
            throw failure
        }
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
    ///   ``CheckoutError/nothingToSuspend`` se il conto è già saldato,
    ///   ``CheckoutError/alreadyFiscalized(_:)`` se la vendita è già stata
    ///   battuta, o l'errore della RT.
    @discardableResult
    func suspend() async throws(CheckoutFailure) -> FiscalEmissionResult {
        publish(.operationStarted(.suspend))
        do {
            try bill.validate()
            if let failure = localCheckoutBlockedFailure() {
                throw failure
            }
            if let lastFiscalEmission, lastFiscalEmission.needsReconciliation {
                throw CheckoutFailure.checkout(.pendingFiscalReconciliation(lastFiscalEmission))
            }
            guard configuration.scenario.supportsSuspendedBills else {
                throw CheckoutFailure.checkout(.suspendedBillsNotSupported(configuration.scenario))
            }
            guard let customer else { throw CheckoutFailure.checkout(.noCustomer) }
            // La vendita si registra una volta sola: un secondo scontrino col non
            // riscosso conterebbe due volte lo stesso corrispettivo.
            guard !session.isSaleFiscalized else {
                throw CheckoutFailure.checkout(.alreadyFiscalized(.scontrino))
            }
            guard outstanding > .zero else { throw CheckoutFailure.checkout(.nothingToSuspend) }
            try beginFiscalEmission(kind: .scontrino)
            defer { fiscalEmissionInProgress = nil }
            try beginExclusiveOperation(.suspend)
            defer { operationInProgress = nil }
            publish(.fiscalEmissionStarted(.scontrino))
            updatePhase(.fiscalEmissionPending(.scontrino))
            let receipt = try previewSuspensionFiscalReceipt(
                session: session,
                fiscalProfile: configuration.fiscalProfile
            ).receipt
            let out = try await emitFiscalReceipt(receipt)
            let emission = try await persistFiscalEmission(
                kind: .scontrino,
                orderId: orderId,
                parentDocumentId: nil,
                outcome: out,
                total: bill.total
            )
            do {
                try await checkout.suspendOrder(orderId: orderId, customerId: customer.id)
            } catch {
                throw CheckoutFailure.repository(String(describing: error))
            }
            await finishFiscalEmission(emission, finalPhase: .suspended(emission))
            return emission
        } catch {
            let failure = mapFailure(error, fallback: CheckoutFailure.repository)
            if !publishReconciliationFailureIfNeeded(operation: .suspend, failure: failure) {
                fail(.suspend, with: failure)
            }
            throw failure
        }
    }
}

extension CheckoutModel {
    /// Il documento da richiamare nel saldo di un sospeso: lo `scontrino` di
    /// questo ordine, quello battuto col non riscosso il giorno del pasto.
    ///
    /// Restituisce `nil` per un conto che sospeso non è mai stato — lì non c'è
    /// niente da richiamare. Per un sospeso, invece, l'assenza è un errore: si
    /// ferma prima di battere, perché un documento uscito dalla RT non si annulla.
    func originalDocumentForSettlement() throws(CheckoutFailure) -> FiscalDocument? {
        guard isSuspended else { return nil }
        guard let original = fiscalDocuments.first(where: { $0.kind == .scontrino }) else {
            throw .checkout(.missingOriginalFiscalDocument)
        }
        guard let docNumber = original.docNumber, !docNumber.isEmpty else {
            throw .checkout(.missingOriginalFiscalDocument)
        }
        return original
    }

    /// Manda il documento alla RT traducendo i guasti hardware in un errore tipizzato.
    func emitFiscalReceipt(_ receipt: FiscalReceipt) async throws(CheckoutFailure) -> FiscalOutcome {
        do {
            return try await fiscal.receipt(receipt)
        } catch let issue as HardwareIssue {
            throw .hardware(issue.displayMessage)
        } catch {
            // `.hardware` si mostra al cassiere: qui non ci va `String(describing:)`,
            // che stamperebbe il nome di un tipo Swift sullo schermo di cassa.
            throw .hardware(String(localized: "Il registratore telematico non ha risposto.", bundle: .module))
        }
    }

    /// Rilegge la sessione dopo un'emissione riuscita e pubblica l'esito.
    ///
    /// Una rilettura fallita **non** diventa il fallimento dell'operazione
    /// fiscale: il documento è già uscito dalla RT, e presentarlo come errore
    /// farebbe credere al cassiere che lo scontrino non sia stato battuto.
    func finishFiscalEmission(_ emission: FiscalEmissionResult, finalPhase: CheckoutPhase) async {
        do {
            try await readSessionState()
            lastFailure = nil
        } catch {
            publish(.operationFailed(operation: .load, failure: error))
        }
        lastFiscalEmission = emission
        publishFiscalCompletion(emission, finalPhase: finalPhase)
    }

    func persistFiscalEmission(
        kind: FiscalDocumentKind,
        orderId: UUID?,
        parentDocumentId: UUID?,
        outcome: FiscalOutcome,
        total: Money
    ) async throws -> FiscalEmissionResult {
        var emission = FiscalEmissionResult(
            kind: kind,
            orderId: orderId,
            parentDocumentId: parentDocumentId,
            documentNumber: outcome.documentNumber,
            total: total,
            transmissionStatus: TransmissionStatus(rawValue: outcome.transmission.rawValue) ?? .sconosciuto,
            transmissionDetail: outcome.transmissionDetail,
            rawResponse: outcome.rawResponse
        )
        lastFiscalEmission = emission

        if let orderId {
            do {
                try await checkout.stampFiscalDocument(orderId: orderId, document: outcome.documentNumber)
                emission.stampedOrder = true
                lastFiscalEmission = emission
            } catch {
                lastFiscalEmission = emission
                throw error
            }
        } else {
            emission.stampedOrder = true
            lastFiscalEmission = emission
        }

        do {
            emission.recordedDocumentId = try await checkout.recordFiscalDocument(
                kind: kind,
                orderId: orderId,
                parentDocumentId: parentDocumentId,
                docNumber: outcome.documentNumber,
                totalCents: total.cents,
                transmissionStatus: emission.transmissionStatus,
                transmissionDetail: outcome.transmissionDetail,
                rawResponse: outcome.rawResponse,
                staffId: staffId
            )
        } catch {
            emission.registryFailureMessage = String(describing: error)
        }
        lastFiscalEmission = emission
        return emission
    }

    func beginFiscalEmission(kind: FiscalDocumentKind) throws {
        if let fiscalEmissionInProgress {
            throw CheckoutFailure.fiscalEmissionAlreadyInProgress(fiscalEmissionInProgress)
        }
        fiscalEmissionInProgress = kind
    }

    func publishFiscalCompletion(_ emission: FiscalEmissionResult, finalPhase: CheckoutPhase) {
        publish(.fiscalEmissionSucceeded(emission))
        if emission.needsReconciliation {
            publish(.reconciliationRequired(emission))
            updatePhase(.needsReconciliation(emission))
        } else {
            updatePhase(finalPhase)
        }
    }

    func publishReconciliationFailureIfNeeded(
        operation: CheckoutOperation,
        failure: CheckoutFailure
    ) -> Bool {
        guard let lastFiscalEmission, lastFiscalEmission.needsReconciliation else { return false }
        lastFailure = failure
        publish(.reconciliationRequired(lastFiscalEmission))
        updatePhase(.needsReconciliation(lastFiscalEmission))
        publish(.operationFailed(operation: operation, failure: failure))
        return true
    }
}
