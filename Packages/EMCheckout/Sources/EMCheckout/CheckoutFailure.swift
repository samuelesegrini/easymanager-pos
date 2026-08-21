public import EMCore
public import EMHardwareKit

/// Un errore tipizzato dell'esperienza di cassa.
public enum CheckoutFailure: Error, Equatable, Sendable {
    case checkout(CheckoutError)
    case fiscal(FiscalReceiptValidationError)
    case repository(String)
    case loyalty(String)
    case hardware(String)
    case validation(CheckoutInputError)
    case overpayment(method: PaymentMethodDB, amount: Money, outstanding: Money)
    case invalidPaymentAmount(method: PaymentMethodDB, amount: Money)
    case paymentMethodDisabled(PaymentMethodDB)
    case manualElectronicPaymentDisabled
    case paymentReversalUnsupported
    case paymentAlreadyFiscalized
    case noPaymentToVoid
    case sessionLocked(CheckoutSessionLockStatus)
    case fiscalEmissionAlreadyInProgress(FiscalDocumentKind)
    case electronicPaymentRecordingFailed(reference: String, reason: String)

    nonisolated public var displayMessage: String {
        switch self {
        case .checkout(.notFullyPaid(let missing)):
            "Mancano ancora \(missing.formatted()) €."
        case .checkout(.noCustomer):
            "Aggancia prima un cliente."
        case .checkout(.nothingToSuspend):
            "Non c'è niente da lasciare in sospeso."
        case .checkout(.suspendedBillsNotSupported(let scenario)):
            "I sospesi non sono disponibili per \(scenario)."
        case .checkout(.pendingFiscalReconciliation(let emission)):
            "Riconcilia il documento \(emission.documentNumber) prima di continuare."
        case .fiscal(.unbalancedReceipt):
            "Il documento fiscale non pareggia il totale del conto."
        case .repository(let message), .loyalty(let message), .hardware(let message):
            message
        case .validation(.invalidSplitWays):
            "Il numero di quote deve essere positivo."
        case .validation(.invalidBill):
            "Il conto contiene dati non validi."
        case .overpayment(let method, let amount, let outstanding):
            "Pagamento \(method.rawValue) da \(amount.formatted()) € rifiutato: restano \(outstanding.formatted()) €."
        case .invalidPaymentAmount(let method, let amount):
            "Pagamento \(method.rawValue) da \(amount.formatted()) € rifiutato."
        case .paymentMethodDisabled(let method):
            "Il metodo \(method.rawValue) non è abilitato su questa cassa."
        case .manualElectronicPaymentDisabled:
            "Il POS manuale non è abilitato su questa cassa."
        case .paymentReversalUnsupported:
            "Questa cassa non supporta l'annullo dei pagamenti."
        case .paymentAlreadyFiscalized:
            "Il pagamento è già legato a un documento fiscale."
        case .noPaymentToVoid:
            "Non ci sono pagamenti da annullare."
        case .sessionLocked(let status):
            switch status {
            case .locked(let stationName, let staffName, _):
                if let staffName {
                    "Conto bloccato da \(stationName) (\(staffName))."
                } else {
                    "Conto bloccato da \(stationName)."
                }
            case .unlocked, .stale:
                "Il conto non è modificabile da questa postazione."
            }
        case .fiscalEmissionAlreadyInProgress:
            "Emissione fiscale già in corso."
        case .electronicPaymentRecordingFailed(let reference, let reason):
            "Pagamento elettronico approvato (rif. \(reference)) ma non registrato: \(reason)"
        }
    }
}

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
    case pendingFiscalReconciliation(FiscalEmissionResult)
}
