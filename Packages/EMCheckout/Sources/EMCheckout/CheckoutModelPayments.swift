internal import EMCoreDomain
public import EMHardwareKit
import EMFiscalIT
public import EMMoney

public extension CheckoutModel {
    /// Riscatta punti: scala il saldo sul database e registra lo sconto come
    /// importo non riscosso, che sul documento fiscale diventa `nonRiscosso`.
    ///
    /// Lo scalo dei punti e la registrazione dello sconto sono **un atto solo**,
    /// affidato a ``CheckoutLoyaltyDataStore/redeemAsPayment(customerId:orderId:points:staffId:)``.
    /// Divisi in due chiamate, una caduta di rete fra loro lascia il cliente
    /// senza punti e il conto senza sconto — e il conto, restando intero, non
    /// segnala nulla a nessuno. Se questa operazione fallisce, non e' successo
    /// niente: il saldo punti e' quello di prima e riprovare e' sicuro.
    @discardableResult
    func redeem(points: Int) async -> CheckoutActionResult {
        guard points > 0 else { return .succeeded(session) }
        // Il lock copre l'intera transazione remota, così un incasso parallelo
        // non consuma il residuo che il riscatto sta per quotare.
        var recorded = 0
        let result = await perform(
            .redeemPoints,
            intent: .redeemPoints,
            rereadsSession: false,
            fallback: CheckoutFailure.loyalty
        ) {
            guard let customer else { throw CheckoutFailure.checkout(.noCustomer) }
            guard points <= redeemablePoints else {
                let requested = multiplyMoney(
                    Money(cents: loyaltySettings.pointValueCents), by: points
                )
                throw CheckoutFailure.overpayment(
                    method: .altro, amount: requested, outstanding: outstanding
                )
            }
            // Una chiamata sola: o scala i punti *e* registra lo sconto, o non
            // fa niente. Non c'e' uno stato intermedio da compensare a mano.
            recorded = try await loyalty.redeemAsPayment(
                customerId: customer.id,
                orderId: orderId,
                points: points,
                staffId: staffId
            )
            guard recorded > 0 else { return }
            // Rileggo entrambi i lati di cio' che e' cambiato: i pagamenti del
            // conto e il saldo punti del cliente. Una rilettura fallita non
            // annulla il riscatto — quello e' gia' committato — quindi non
            // diventa il fallimento dell'operazione.
            do {
                payments = try await checkout.payments(orderId: orderId)
                self.customer = try await loyalty.byId(customer.id)
            } catch {
                publish(.operationFailed(
                    operation: .load,
                    failure: mapFailure(error, fallback: CheckoutFailure.repository)
                ))
            }
            lastChangeDue = .zero
        }
        switch result {
        case .success:
            guard recorded > 0 else { return .succeeded(session) }
            publish(.paymentRecorded(
                method: .altro, amount: Money(cents: recorded), session: session
            ))
            return .succeeded(session)
        case .failure(let failure):
            return .failed(failure)
        }
    }

    /// Incassa una quota in buoni pasto.
    ///
    /// L'eccedenza si perde: su un buono non si dà resto, e registrarne il
    /// valore pieno gonfierebbe l'incasso di denaro che nessuno ha ricevuto.
    /// - Parameters:
    ///   - value: Il valore facciale del buono.
    ///   - count: Quanti buoni consegna il cliente.
    @discardableResult
    func takeVoucher(value: Money, count: Int) async -> CheckoutActionResult {
        // I buoni non hanno guardie proprie: riconciliazione pendente e metodo
        // spento sono blocchi di `.recordPayment(.buonoPasto)`, e `record` li
        // chiede alla tabella come ogni altro incasso.
        await record(
            method: .buonoPasto,
            amount: multiplyMoney(value, by: count),
            posReference: nil
        )
    }

    /// Incassa una quota in contanti.
    @discardableResult
    func takeCash(_ amount: Money) async -> CheckoutActionResult {
        await record(method: .contanti, amount: amount, posReference: nil)
    }

    /// Incassa tutto il residuo in contanti.
    @discardableResult
    func takeRemainingCash(tendered: Money? = nil) async -> CheckoutActionResult {
        await takeCash(tendered ?? outstanding)
    }

    /// Incassa una quota elettronica. Con un terminale configurato la manda al POS
    /// (importo non ridigitato); l'esito decide se si registra. Senza terminale
    /// (POS manuale) si registra come approvata col riferimento passato.
    /// - Returns: L'esito del terminale, o `.approved` (manuale).
    @discardableResult
    func takeElectronic(_ amount: Money, manualReference: String? = nil) async -> PaymentOutcome {
        publish(.operationStarted(.electronicPayment))
        // Il lock copre anche l'attesa del terminale: è lunga, e senza di essa un
        // secondo incasso passerebbe mentre la carta è ancora in lettura.
        do {
            try beginExclusiveOperation(.electronicPayment)
        } catch {
            fail(.electronicPayment, with: error)
            return .declined(reason: error.displayMessage)
        }
        defer { operationInProgress = nil }
        if let failure = pendingFiscalReconciliationFailure() {
            fail(.electronicPayment, with: failure)
            return .declined(reason: failure.displayMessage)
        }
        guard canRecordPayment(method: .pos, amount: amount) else {
            let failure = lastFailure ?? .invalidPaymentAmount(method: .pos, amount: amount)
            fail(.electronicPayment, with: failure)
            return .declined(reason: lastFailure?.displayMessage ?? "importo non valido")
        }

        let outcome: PaymentOutcome
        if let terminal {
            do {
                outcome = try await terminal.pay(amount)
            } catch let error as HardwareIssue {
                fail(.electronicPayment, with: .hardware(error.displayMessage))
                return .declined(reason: error.displayMessage)
            } catch {
                let messaggio = String(localized: "Il terminale di pagamento non e' raggiungibile.", bundle: .module)
                fail(.electronicPayment, with: .hardware(messaggio))
                return .declined(reason: messaggio)
            }
        } else {
            guard configuration.paymentPolicy.allowsManualElectronicReference else {
                let failure = CheckoutFailure.manualElectronicPaymentDisabled
                fail(.electronicPayment, with: failure)
                return .declined(reason: failure.displayMessage)
            }
            outcome = .approved(reference: manualReference ?? "manuale")
        }
        switch outcome {
        case .approved(let ref):
            let result = await recordLocked(method: .pos, amount: amount, posReference: ref)
            if case .failed(let failure) = result {
                let recordingFailure = CheckoutFailure.electronicPaymentRecordingFailed(
                    reference: ref,
                    reason: failure.displayMessage
                )
                fail(.electronicPayment, with: recordingFailure)
                return .declined(reason: recordingFailure.displayMessage)
            }
        case .declined(let reason):
            // Un rifiuto del terminale non lancia: arriva come esito, e senza
            // questo la cassa lo riceveva e non lo diceva a nessuno. Il
            // cassiere vedeva la schermata immobile e ribatteva la carta.
            fail(.electronicPayment, with: .hardware(reason))
        case .cancelled:
            fail(.electronicPayment, with: .hardware(String(
                localized: "Pagamento annullato sul terminale.",
                bundle: .module
            )))
        }
        return outcome
    }

    /// Incassa tutto il residuo con pagamento elettronico.
    @discardableResult
    func takeRemainingElectronic(manualReference: String? = nil) async -> PaymentOutcome {
        await takeElectronic(outstanding, manualReference: manualReference)
    }

    /// Annulla l'ultimo pagamento registrato, se lo store lo supporta e se il
    /// pagamento non è ancora collegato a un documento fiscale.
    @discardableResult
    func voidLastPayment() async -> CheckoutActionResult {
        var voided: Payment?
        let result = await perform(.voidLastPayment, rereadsSession: false) {
            guard let reversible = reversals else {
                throw CheckoutFailure.paymentReversalUnsupported
            }
            guard let payment = payments.last else {
                throw CheckoutFailure.noPaymentToVoid
            }
            guard lastFiscalEmission == nil, payment.fiscalDocument == nil else {
                throw CheckoutFailure.paymentAlreadyFiscalized
            }
            try await reversible.voidPayment(id: payment.id, orderId: orderId, staffId: staffId)
            payments = try await checkout.payments(orderId: orderId)
            lastChangeDue = .zero
            voided = payment
        }
        switch result {
        case .success:
            if let voided { publish(.paymentVoided(voided, session: session)) }
            return .succeeded(session)
        case .failure(let failure):
            return .failed(failure)
        }
    }
}

extension CheckoutModel {
    /// Registra un pagamento prendendo il lock delle operazioni di cassa.
    func record(method: PaymentMethodDB, amount: Money, posReference: String?) async -> CheckoutActionResult {
        let result = await perform(
            .recordPayment(method),
            intent: .recordPayment(method),
            exclusive: true,
            rereadsSession: false
        ) {
            try await recordPaymentEffect(method: method, amount: amount, posReference: posReference)
        }
        return finishRecording(result, method: method)
    }

    /// Registra un pagamento assumendo che il lock sia già stato preso.
    ///
    /// La usano le operazioni che devono tenere il lock anche **prima** della
    /// registrazione — l'incasso elettronico attraverso l'attesa del POS, il
    /// riscatto punti attraverso la scalata del saldo — perché rilasciarlo e
    /// riprenderlo riaprirebbe la finestra che il lock serve a chiudere.
    func recordLocked(method: PaymentMethodDB, amount: Money, posReference: String?) async -> CheckoutActionResult {
        let result = await perform(
            .recordPayment(method),
            intent: .recordPayment(method),
            exclusive: false,
            rereadsSession: false
        ) {
            try await recordPaymentEffect(method: method, amount: amount, posReference: posReference)
        }
        return finishRecording(result, method: method)
    }

    /// Ciò che registrare un pagamento fa davvero: quota, scrive, rilegge.
    private func recordPaymentEffect(
        method: PaymentMethodDB,
        amount: Money,
        posReference: String?
    ) async throws -> CheckoutPaymentQuote {
        let quote = try quotePayment(
            method: method,
            tendered: amount,
            outstanding: outstanding,
            policy: configuration.paymentPolicy
        )
        _ = try await checkout.recordPayment(CheckoutPaymentIntake(
            orderID: orderId,
            method: method,
            amount: quote.amountToRecord,
            posReference: posReference,
            staffID: staffId,
            customerID: customer?.id
        ))
        payments = try await checkout.payments(orderId: orderId)
        lastChangeDue = quote.changeDue
        return quote
    }

    private func finishRecording(
        _ result: Result<CheckoutPaymentQuote, CheckoutFailure>,
        method: PaymentMethodDB
    ) -> CheckoutActionResult {
        switch result {
        case .success(let quote):
            if quote.changeDue > .zero {
                publish(.changeDue(quote.changeDue))
            }
            publish(.paymentRecorded(method: method, amount: quote.amountToRecord, session: session))
            return .succeeded(session)
        case .failure(let failure):
            return .failed(failure)
        }
    }

    func canRecordPayment(method: PaymentMethodDB, amount: Money) -> Bool {
        do {
            _ = try quotePayment(
                method: method,
                tendered: amount,
                outstanding: outstanding,
                policy: configuration.paymentPolicy
            )
            return true
        } catch {
            lastFailure = error
            return false
        }
    }
}
