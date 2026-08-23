public import EMCoreDomain
import EMHardwareKit
import EMFiscalIT
public import EMMoney
public import EMDesignSystem

/// Un errore tipizzato dell'esperienza di cassa.
public enum CheckoutFailure: FallimentoLeggibile, Equatable, Sendable {
    case checkout(CheckoutError)
    case fiscal(FiscalReceiptValidationError)
    /// Guasto di persistenza. La stringa è **diagnostica**, non da mostrare.
    ///
    /// Ci finiscono gli errori di PostgREST così come arrivano — codici `23514`,
    /// `42501`, frammenti di JSON. Si leggono da ``diagnosticDetail`` e dal log
    /// eventi; ``displayMessage`` ne dà una versione per il cassiere.
    case repository(String)
    /// The server may have committed a protected mutation even though its
    /// response was lost or the caller was cancelled. Never retry blindly.
    case mutationOutcomeUncertain(String?)
    /// Guasto sull'anagrafica punti. La stringa è **diagnostica**, non da mostrare.
    case loyalty(String)
    /// Guasto di un dispositivo, con un messaggio **già scritto per l'operatore**.
    ///
    /// A differenza di ``repository(_:)`` e ``loyalty(_:)`` questa stringa si
    /// mostra: arriva da `HardwareIssue.displayMessage`, che è curato per la UI.
    /// Chi costruisce il caso da un errore sconosciuto passa una frase
    /// localizzata, non `String(describing:)`.
    case hardware(String)
    case validation(CheckoutInputError)
    case overpayment(method: PaymentMethodDB, amount: Money, outstanding: Money)
    case invalidPaymentAmount(method: PaymentMethodDB, amount: Money)
    case paymentMethodDisabled(PaymentMethodDB)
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

    public var displayMessage: String {
        switch self {
        case .checkout(.notFullyPaid(let missing)):
            String(localized: "Mancano ancora \(EMMoneyFormat.testo(cents: missing.cents)).", bundle: .module)
        case .checkout(.noCustomer):
            String(localized: "Aggancia prima un cliente.", bundle: .module)
        case .checkout(.emptyBill):
            String(localized: "Il conto non ha righe da battere.", bundle: .module)
        case .checkout(.alreadySuspended):
            String(localized: "Il conto è già in sospeso.", bundle: .module)
        case .checkout(.noOutstandingAmount):
            String(localized: "Non resta nulla da incassare.", bundle: .module)
        case .checkout(.nothingToSuspend):
            String(localized: "Non c'è niente da lasciare in sospeso.", bundle: .module)
        case .checkout(.suspendedBillsNotSupported(let scenario)):
            String(localized: "I sospesi non sono disponibili per \(scenario.displayName).", bundle: .module)
        case .checkout(.needsReconciliation(let emission)):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        case .checkout(.alreadyFiscalized(let kind)):
            String(localized: "Il conto ha già il documento \(kind.rawValue): per rettificare serve un reso.", bundle: .module)
        case .checkout(.missingOriginalFiscalDocument):
            String(localized: "Manca lo scontrino originale da richiamare nel documento di saldo.", bundle: .module)
        case .operationAlreadyInProgress:
            String(localized: "C'è già un'operazione di cassa in corso: attendi che finisca.", bundle: .module)
        case .fiscal(.unbalancedReceipt):
            String(localized: "Il documento fiscale non pareggia il totale del conto.", bundle: .module)
        // Il dettaglio grezzo NON si mostra: e' un errore di PostgREST, e al
        // cassiere arriverebbe un `23514` o il nome di un tipo Swift. Resta
        // leggibile in ``diagnosticDetail`` e nel log eventi.
        case .repository:
            String(localized: "Il conto non si e' salvato. Riprova; se insiste, controlla la connessione.", bundle: .module)
        case .mutationOutcomeUncertain:
            String(localized: "Esito incerto: rileggi e riconcilia il conto prima di ripetere l'operazione.", bundle: .module)
        case .loyalty:
            String(localized: "L'operazione sui punti non e' riuscita. Il saldo del cliente non e' cambiato.", bundle: .module)
        case .hardware(let message):
            message
        case .validation(.invalidSplitWays):
            String(localized: "Il numero di quote deve essere positivo.", bundle: .module)
        case .validation(.invalidBill):
            String(localized: "Il conto contiene dati non validi.", bundle: .module)
        case .overpayment(let method, let amount, let outstanding):
            String(localized: "Pagamento \(method.rawValue) da \(EMMoneyFormat.testo(cents: amount.cents)) rifiutato: restano \(EMMoneyFormat.testo(cents: outstanding.cents)).", bundle: .module)
        case .invalidPaymentAmount(let method, let amount):
            String(localized: "Pagamento \(method.rawValue) da \(EMMoneyFormat.testo(cents: amount.cents)) rifiutato.", bundle: .module)
        case .paymentMethodDisabled(let method):
            String(localized: "Il metodo \(method.rawValue) non è abilitato su questa cassa.", bundle: .module)
        case .manualElectronicPaymentDisabled:
            String(localized: "Il POS manuale non è abilitato su questa cassa.", bundle: .module)
        case .paymentReversalUnsupported:
            String(localized: "Questa cassa non supporta l'annullo dei pagamenti.", bundle: .module)
        case .cashierAdjustmentsUnsupported:
            String(localized: "Questa cassa non supporta sconti e mance.", bundle: .module)
        case .invalidDiscount(let amount, let maximum):
            String(localized: "Sconto di \(EMMoneyFormat.testo(cents: amount.cents)) rifiutato: il massimo e' \(EMMoneyFormat.testo(cents: maximum.cents)).", bundle: .module)
        case .discountBelowAmountPaid(let paid):
            String(localized: "Lo sconto scenderebbe sotto i \(EMMoneyFormat.testo(cents: paid.cents)) gia' incassati.", bundle: .module)
        case .invalidTip(let amount):
            String(localized: "Mancia di \(EMMoneyFormat.testo(cents: amount.cents)) rifiutata: dev'essere positiva.", bundle: .module)
        case .paymentAlreadyFiscalized:
            String(localized: "Il pagamento è già legato a un documento fiscale.", bundle: .module)
        case .noPaymentToVoid:
            String(localized: "Non ci sono pagamenti da annullare.", bundle: .module)
        case .fiscalEmissionAlreadyInProgress:
            String(localized: "Emissione fiscale già in corso.", bundle: .module)
        case .electronicPaymentRecordingFailed(let reference, let reason):
            String(localized: "Pagamento elettronico approvato (rif. \(reference)) ma non registrato: \(reason)", bundle: .module)
        }
    }

    /// Il dettaglio tecnico del guasto, quando ce n'e' uno.
    ///
    /// Serve a chi deve capire *cosa* e' successo — supporto, log, schermata di
    /// diagnostica — e non va mostrato in cassa: ``displayMessage`` esiste per
    /// quello. Su un guasto di persistenza qui c'e' l'errore di PostgREST
    /// integrale, che e' l'unica cosa con cui si apre un ticket utile.
    public var diagnosticDetail: String? {
        switch self {
        case .repository(let detail), .loyalty(let detail), .hardware(let detail):
            detail
        case .mutationOutcomeUncertain(let detail):
            detail
        case .electronicPaymentRecordingFailed(_, let reason):
            reason
        case .checkout, .fiscal, .validation, .overpayment, .invalidPaymentAmount,
             .paymentMethodDisabled, .manualElectronicPaymentDisabled,
             .paymentReversalUnsupported, .paymentAlreadyFiscalized, .noPaymentToVoid,
             .cashierAdjustmentsUnsupported, .invalidDiscount, .discountBelowAmountPaid, .invalidTip,
             .fiscalEmissionAlreadyInProgress, .operationAlreadyInProgress:
            nil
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
