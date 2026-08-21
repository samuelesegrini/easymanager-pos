public import EMCore
public import EMHardwareKit
internal import EMDesignSystem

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
    /// Un'altra operazione di cassa sta già muovendo denaro su questo conto.
    ///
    /// Serve perché fra la quotazione di un pagamento e la sua registrazione c'è
    /// un'attesa — la rete, o il POS — e in quella finestra un secondo incasso
    /// leggerebbe lo stesso residuo, incassandolo due volte.
    case operationAlreadyInProgress(CheckoutOperation)
    case electronicPaymentRecordingFailed(reference: String, reason: String)

    public var displayMessage: String {
        switch self {
        case .checkout(.notFullyPaid(let missing)):
            String(localized: "Mancano ancora \(EMMoney.testo(cents: missing.cents)).", bundle: .module)
        case .checkout(.noCustomer):
            String(localized: "Aggancia prima un cliente.", bundle: .module)
        case .checkout(.nothingToSuspend):
            String(localized: "Non c'è niente da lasciare in sospeso.", bundle: .module)
        case .checkout(.suspendedBillsNotSupported(let scenario)):
            String(localized: "I sospesi non sono disponibili per \(scenario.displayName).", bundle: .module)
        case .checkout(.pendingFiscalReconciliation(let emission)):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        case .checkout(.alreadyFiscalized(let kind)):
            String(localized: "Il conto ha già il documento \(kind.rawValue): per rettificare serve un reso.", bundle: .module)
        case .checkout(.missingOriginalFiscalDocument):
            String(localized: "Manca lo scontrino originale da richiamare nel documento di saldo.", bundle: .module)
        case .operationAlreadyInProgress:
            String(localized: "C'è già un'operazione di cassa in corso: attendi che finisca.", bundle: .module)
        case .fiscal(.unbalancedReceipt):
            String(localized: "Il documento fiscale non pareggia il totale del conto.", bundle: .module)
        case .repository(let message), .loyalty(let message), .hardware(let message):
            message
        case .validation(.invalidSplitWays):
            String(localized: "Il numero di quote deve essere positivo.", bundle: .module)
        case .validation(.invalidBill):
            String(localized: "Il conto contiene dati non validi.", bundle: .module)
        case .overpayment(let method, let amount, let outstanding):
            String(localized: "Pagamento \(method.rawValue) da \(EMMoney.testo(cents: amount.cents)) rifiutato: restano \(EMMoney.testo(cents: outstanding.cents)).", bundle: .module)
        case .invalidPaymentAmount(let method, let amount):
            String(localized: "Pagamento \(method.rawValue) da \(EMMoney.testo(cents: amount.cents)) rifiutato.", bundle: .module)
        case .paymentMethodDisabled(let method):
            String(localized: "Il metodo \(method.rawValue) non è abilitato su questa cassa.", bundle: .module)
        case .manualElectronicPaymentDisabled:
            String(localized: "Il POS manuale non è abilitato su questa cassa.", bundle: .module)
        case .paymentReversalUnsupported:
            String(localized: "Questa cassa non supporta l'annullo dei pagamenti.", bundle: .module)
        case .paymentAlreadyFiscalized:
            String(localized: "Il pagamento è già legato a un documento fiscale.", bundle: .module)
        case .noPaymentToVoid:
            String(localized: "Non ci sono pagamenti da annullare.", bundle: .module)
        case .sessionLocked(let status):
            switch status {
            case .locked(let stationName, let staffName, _):
                if let staffName {
                    String(localized: "Conto bloccato da \(stationName) (\(staffName)).", bundle: .module)
                } else {
                    String(localized: "Conto bloccato da \(stationName).", bundle: .module)
                }
            case .unlocked, .stale:
                String(localized: "Il conto non è modificabile da questa postazione.", bundle: .module)
            }
        case .fiscalEmissionAlreadyInProgress:
            String(localized: "Emissione fiscale già in corso.", bundle: .module)
        case .electronicPaymentRecordingFailed(let reference, let reason):
            String(localized: "Pagamento elettronico approvato (rif. \(reference)) ma non registrato: \(reason)", bundle: .module)
        }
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
    case pendingFiscalReconciliation(FiscalEmissionResult)
    /// L'ordine ha già ricevuto questo documento fiscale: ribatterlo conterebbe
    /// due volte lo stesso corrispettivo. Per rettificare serve un reso.
    case alreadyFiscalized(FiscalDocumentKind)
    /// Il saldo di un sospeso deve richiamare gli estremi del documento battuto
    /// il giorno del pasto, e quel documento non si trova.
    case missingOriginalFiscalDocument
}
