public import EMMoney

/// Un errore tipizzato dell'esperienza di cassa.
public enum CheckoutFailure: Error, Equatable, Sendable {
    case checkout(CheckoutError)
    case fiscal(FiscalReceiptValidationError)
    /// Guasto di persistenza. La stringa è **diagnostica**, non da mostrare.
    ///
    /// Ci finiscono i codici e i payload tecnici dell'adapter. Si leggono da
    /// ``diagnosticDetail`` e dal log eventi; la UI decide come presentarli.
    case repository(String)
    /// The server may have committed a protected mutation even though its
    /// response was lost or the caller was cancelled. Never retry blindly.
    case mutationOutcomeUncertain(String?)
    /// Guasto sull'anagrafica punti. La stringa è **diagnostica**, non da mostrare.
    case loyalty(String)
    /// Guasto di un dispositivo, conservato come dettaglio diagnostico.
    case hardware(String)
    case validation(CheckoutInputError)
    case overpayment(method: CheckoutPaymentMethod, amount: Money, outstanding: Money)
    case invalidPaymentAmount(method: CheckoutPaymentMethod, amount: Money)
    case paymentMethodDisabled(CheckoutPaymentMethod)
    case manualElectronicPaymentDisabled
    case paymentReversalUnsupported
    /// Questa cassa non sa applicare sconti né registrare mance.
    case cashierAdjustmentsUnsupported
    /// Lo sconto chiesto è negativo o supera il tetto della postazione.
    case invalidDiscount(amount: Money, maximum: Money)
    /// Lo sconto porterebbe il dovuto sotto quanto già incassato.
    case discountBelowAmountPaid(paid: Money)
    /// La mancia dev'essere positiva: zero non si registra.
    case invalidTip(amount: Money)
    case paymentAlreadyFiscalized
    case noPaymentToVoid
    case fiscalEmissionAlreadyInProgress(FiscalDocumentKind)
    /// Un'altra operazione di cassa sta già muovendo denaro su questo conto.
    ///
    /// Serve perché fra la quotazione di un pagamento e la sua registrazione c'è
    /// un'attesa — la rete, o il POS — e in quella finestra un secondo incasso
    /// leggerebbe lo stesso residuo, incassandolo due volte.
    case operationAlreadyInProgress(CheckoutOperation)
    case electronicPaymentRecordingFailed(reference: String, reason: String)
    /// Il POS ha rifiutato la carta. Si può riprovare.
    case paymentDeclined(String)
    /// Il cliente o il cassiere ha annullato sul POS. Si può riprovare.
    case paymentCancelled
    /// Questa cassa non permette di chiudere un conto senza scontrino.
    case closingWithoutReceiptDisabled
    /// L'importo non è mai arrivato al POS. Si può riprovare.
    case paymentNotSent(String)
    /// Il POS ha ricevuto l'importo e non se ne conosce l'esito. **Non** si può
    /// riprovare finché non si verifica: il cliente può aver pagato.
    case terminalPaymentPending(CheckoutTerminalAttempt)
    /// Un altro conto, o questo, ha un pagamento con carta da verificare.
    case paymentTerminalBusy
    /// La postazione non ha un registratore telematico.
    case fiscalDeviceMissing
    /// La RT non ha risposto: può aver stampato oppure no.
    case fiscalOutcomeUnknown
    /// Il codice lotteria non è ammesso su questo conto.
    case lotteryNeedsElectronicPayment

    /// Il dettaglio tecnico del guasto, quando ce n'e' uno.
    ///
    /// Serve a chi deve capire *cosa* e' successo — supporto, log, schermata di
    /// diagnostica — e non va mostrato direttamente in cassa. Su un guasto di
    /// persistenza conserva il dettaglio integrale con cui aprire un ticket.
    public var diagnosticDetail: String? {
        switch self {
        case .repository(let detail), .loyalty(let detail), .hardware(let detail):
            detail
        case .mutationOutcomeUncertain(let detail):
            detail
        case .paymentDeclined(let detail), .paymentNotSent(let detail):
            detail
        case .terminalPaymentPending(let attempt):
            attempt.detail
        case .electronicPaymentRecordingFailed(let reference, let reason):
            "reference=\(reference); \(reason)"
        case .checkout, .fiscal, .validation, .overpayment, .invalidPaymentAmount,
             .paymentMethodDisabled, .manualElectronicPaymentDisabled,
             .paymentReversalUnsupported, .paymentAlreadyFiscalized, .noPaymentToVoid,
             .cashierAdjustmentsUnsupported, .invalidDiscount, .discountBelowAmountPaid, .invalidTip,
             .fiscalEmissionAlreadyInProgress, .operationAlreadyInProgress,
             .paymentTerminalBusy, .paymentCancelled, .closingWithoutReceiptDisabled, .fiscalDeviceMissing, .fiscalOutcomeUnknown,
             .lotteryNeedsElectronicPayment:
            nil
        }
    }

    /// Stable, non-localized identifier suitable for logs, metrics, and
    /// machine-readable payment-terminal outcomes.
    public var diagnosticCode: String {
        switch self {
        case .checkout: "checkout"
        case .fiscal: "fiscal"
        case .repository: "repository"
        case .mutationOutcomeUncertain: "mutation-outcome-uncertain"
        case .loyalty: "loyalty"
        case .hardware: "hardware"
        case .validation: "validation"
        case .overpayment: "overpayment"
        case .invalidPaymentAmount: "invalid-payment-amount"
        case .paymentMethodDisabled: "payment-method-disabled"
        case .manualElectronicPaymentDisabled: "manual-electronic-payment-disabled"
        case .paymentReversalUnsupported: "payment-reversal-unsupported"
        case .cashierAdjustmentsUnsupported: "cashier-adjustments-unsupported"
        case .invalidDiscount: "invalid-discount"
        case .discountBelowAmountPaid: "discount-below-amount-paid"
        case .invalidTip: "invalid-tip"
        case .paymentAlreadyFiscalized: "payment-already-fiscalized"
        case .noPaymentToVoid: "no-payment-to-void"
        case .fiscalEmissionAlreadyInProgress: "fiscal-emission-already-in-progress"
        case .operationAlreadyInProgress: "operation-already-in-progress"
        case .electronicPaymentRecordingFailed: "electronic-payment-recording-failed"
        case .paymentDeclined: "payment-declined"
        case .paymentCancelled: "payment-cancelled"
        case .closingWithoutReceiptDisabled: "closing-without-receipt-disabled"
        case .paymentNotSent: "payment-not-sent"
        case .terminalPaymentPending: "terminal-payment-pending"
        case .paymentTerminalBusy: "payment-terminal-busy"
        case .fiscalDeviceMissing: "fiscal-device-missing"
        case .fiscalOutcomeUnknown: "fiscal-outcome-unknown"
        case .lotteryNeedsElectronicPayment: "lottery-needs-electronic-payment"
        }
    }

    /// Diagnostic text that deliberately avoids presentation and localization.
    public var diagnosticDescription: String {
        guard let diagnosticDetail, !diagnosticDetail.isEmpty else { return diagnosticCode }
        return "\(diagnosticCode): \(diagnosticDetail)"
    }
}

/// Errori di dominio che bloccano saldo, sospensione o riconciliazione fiscale.
public enum CheckoutError: Error, Equatable, Sendable {
    /// Si è chiesto di battere lo scontrino con del dovuto ancora scoperto.
    case notFullyPaid(missing: Money)
    /// Si è chiesto di sospendere senza aver agganciato un cliente: il debito
    /// dev'essere di qualcuno, o non è un debito.
    case noCustomer
    /// Non c'è niente da sospendere: il conto è già saldato.
    case nothingToSuspend
    /// Il contesto operativo non supporta i conti sospesi.
    case suspendedBillsNotSupported(CheckoutScenario)
    /// C'è già un documento emesso dalla RT che deve essere riconciliato prima di proseguire.
    case needsReconciliation(FiscalEmissionResult)
    /// L'ordine ha già ricevuto questo documento fiscale: ribatterlo conterebbe
    /// due volte lo stesso corrispettivo. Per rettificare serve un reso.
    case alreadyFiscalized(FiscalDocumentKind)
    /// Il saldo di un sospeso deve richiamare gli estremi del documento battuto
    /// il giorno del pasto, e quel documento non si trova.
    case missingOriginalFiscalDocument
    /// Il conto non ha righe: non c'è niente da emettere.
    case emptyBill
    /// Il conto è già in sospeso: sospenderlo di nuovo emetterebbe un secondo
    /// documento per lo stesso corrispettivo non riscosso.
    case alreadySuspended
    /// Non c'è residuo da incassare: il conto è già coperto.
    case noOutstandingAmount
}
