internal import Foundation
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
        // I blocchi del saldo — conto invalido, conto vuoto, residuo scoperto,
        // documento già emesso, riconciliazione pendente — sono gli stessi che
        // spengono il pulsante. Erano riscritti qui a mano, e le due liste si
        // erano allontanate.
        let result = await perform(
            .settle,
            intent: .settle,
            exclusive: false,
            rereadsSession: false
        ) {
            let documentKind = session.settlementFiscalKind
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
                customer: receiptCustomer,
                fiscalProfile: configuration.fiscalProfile
            ).receipt
            let emission = try await fiscalEmitter.emit(
                receipt,
                kind: documentKind,
                orderID: orderId,
                parentDocumentID: richiamato?.id,
                total: bill.total
            )
            lastFiscalEmission = emission
            await finishFiscalEmission(emission, finalPhase: .settled(emission))
            return emission
        }
        switch result {
        case .success(let emission):
            fiscalOutcomeUnknown = false
            return emission
        case .failure(let failure):
            if failure == .fiscalOutcomeUnknown { fiscalOutcomeUnknown = true }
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
        // Gli stessi blocchi che spengono il pulsante: cliente, scenario,
        // vendita già battuta, residuo da lasciare, riconciliazione pendente.
        let result = await perform(
            .suspend,
            intent: .suspend,
            exclusive: false,
            rereadsSession: false
        ) {
            guard let customer else { throw CheckoutFailure.checkout(.noCustomer) }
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
            let emission = try await fiscalEmitter.emit(
                receipt,
                kind: .scontrino,
                orderID: orderId,
                total: bill.total
            )
            lastFiscalEmission = emission
            do {
                try await checkout.suspendOrder(orderId: orderId, customerId: customer.id)
            } catch {
                throw mapFailure(error, fallback: CheckoutFailure.repository)
            }
            await finishFiscalEmission(emission, finalPhase: .suspended(emission))
            return emission
        }
        switch result {
        case .success(let emission): return emission
        case .failure(let failure): throw failure
        }
    }
}

public extension CheckoutModel {
    /// Il codice da stampare sullo scontrino, `nil` per toglierlo.
    ///
    /// Va deciso prima di battere: dopo non si aggiunge più.
    func setReceiptCustomer(_ customer: CheckoutReceiptCustomer?) {
        receiptCustomer = customer
    }

    /// Chiude un conto **già pagato** senza scontrino, perché la RT non stampa.
    ///
    /// La vendita resta segnata ``FiscalDocumentKind/emergenza``, con lo
    /// scomposto per aliquota che la procedura di emergenza chiede. Prima di
    /// chiamarla qualcuno deve aver guardato che la RT non abbia stampato.
    func closeWithoutReceipt(reason: String) async throws(CheckoutFailure) {
        let result = await perform(
            .closeWithoutReceipt,
            intent: .closeWithoutReceipt
        ) {
            guard configuration.allowsClosingWithoutReceipt else {
                throw CheckoutFailure.closingWithoutReceiptDisabled
            }
            let receipt = try previewSettlementFiscalReceipt(
                session: session, fiscalProfile: configuration.fiscalProfile
            ).receipt
            _ = try await fiscalEmitter.recordEmergency(
                receipt, orderID: orderId, total: bill.total, reason: reason
            )
            fiscalOutcomeUnknown = false
        }
        switch result {
        case .success: publish(.closedWithoutReceipt(bill.total))
        case .failure(let failure): throw failure
        }
    }

    /// Registra lo scontrino che la RT ha stampato senza che la cassa ne avesse
    /// la risposta, con il numero letto sulla carta.
    @discardableResult
    func recordPrintedReceipt(
        documentNumber: String
    ) async throws(CheckoutFailure) -> FiscalEmissionResult {
        let result = await perform(.settle, intent: .settle, rereadsSession: false) {
            let original = try originalDocumentForSettlement()
            let kind = session.settlementFiscalKind
            let receipt = try previewSettlementFiscalReceipt(
                session: session, originalDocument: original,
                fiscalProfile: configuration.fiscalProfile
            ).receipt
            let emission = await fiscalEmitter.recordPrinted(
                receipt, documentNumber: documentNumber, kind: kind, orderID: orderId,
                parentDocumentID: original?.id, total: bill.total
            )
            lastFiscalEmission = emission
            fiscalOutcomeUnknown = false
            await finishFiscalEmission(emission, finalPhase: .settled(emission))
            return emission
        }
        switch result {
        case .success(let emission): return emission
        case .failure(let failure): throw failure
        }
    }

    /// `true` quando il conto è pagato, non ha ancora un documento e la cassa
    /// permette di chiuderlo da regolarizzare.
    var canCloseWithoutReceipt: Bool {
        configuration.allowsClosingWithoutReceipt
            && checkoutBlockers(for: .closeWithoutReceipt, in: blockerContext).isEmpty
    }
}

extension CheckoutModel {
    /// L'emissione fiscale della cassa: batte sul dispositivo che le è stato
    /// dato, e registra sullo stesso store dei pagamenti.
    var fiscalEmitter: CheckoutFiscalEmitter {
        CheckoutFiscalEmitter(
            issuer: fiscal,
            registry: checkout,
            staffID: staffId,
            fiscalProfile: configuration.fiscalProfile
        )
    }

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
