internal import Foundation
public import EMCheckout
internal import EMDesignSystem

public extension CheckoutScenario {
    /// Nome localizzato dello scenario per la UI standard.
    var displayName: String {
        switch id {
        case CheckoutScenario.restaurant.id:
            String(localized: "ristorante", bundle: .module)
        case CheckoutScenario.quickService.id:
            String(localized: "banco veloce", bundle: .module)
        case CheckoutScenario.retail.id:
            String(localized: "negozio", bundle: .module)
        default:
            id
        }
    }
}

public extension FiscalDocumentKind {
    /// Etichetta localizzata per il registro documenti.
    var etichetta: String {
        switch self {
        case .scontrino: String(localized: "Scontrino", bundle: .module)
        case .reso: String(localized: "Reso", bundle: .module)
        case .preconto: String(localized: "Preconto", bundle: .module)
        case .saldoSospeso: String(localized: "Saldo sospeso", bundle: .module)
        case .emergenza: String(localized: "Da regolarizzare", bundle: .module)
        }
    }
}

public extension CheckoutDataFailure {
    var displayMessage: String {
        switch self {
        case .cancelled: String(localized: "Operazione annullata.", bundle: .module)
        case .mutationMayHaveCommitted:
            String(localized: "Esito incerto: rileggi i dati prima di riprovare.", bundle: .module)
        case .connectivity: String(localized: "Server non raggiungibile.", bundle: .module)
        case .unauthenticated: String(localized: "Sessione scaduta.", bundle: .module)
        case .forbidden: String(localized: "Operazione non consentita.", bundle: .module)
        case .rejected: String(localized: "Operazione rifiutata.", bundle: .module)
        case .invalidResponse: String(localized: "Risposta del server non valida.", bundle: .module)
        case .backend: String(localized: "Operazione non riuscita.", bundle: .module)
        case .paymentTerminalBusy:
            String(localized: "C'è già un pagamento con carta da verificare.", bundle: .module)
        case .duplicatePaymentReference:
            String(localized: "Quell'operazione del POS ha già pagato un altro conto.", bundle: .module)
        }
    }
}

public extension CheckoutFailure {
    var displayMessage: String {
        switch self {
        case .checkout(.notFullyPaid(let missing)):
            String(localized: "Mancano ancora \(EMMoneyFormat.testo(missing)).", bundle: .module)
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
            String(localized: "Pagamento \(method.rawValue) da \(EMMoneyFormat.testo(amount)) rifiutato: restano \(EMMoneyFormat.testo(outstanding)).", bundle: .module)
        case .invalidPaymentAmount(let method, let amount):
            String(localized: "Pagamento \(method.rawValue) da \(EMMoneyFormat.testo(amount)) rifiutato.", bundle: .module)
        case .paymentMethodDisabled(let method):
            String(localized: "Il metodo \(method.rawValue) non è abilitato su questa cassa.", bundle: .module)
        case .manualElectronicPaymentDisabled:
            String(localized: "Il POS manuale non è abilitato su questa cassa.", bundle: .module)
        case .paymentReversalUnsupported:
            String(localized: "Questa cassa non supporta l'annullo dei pagamenti.", bundle: .module)
        case .cashierAdjustmentsUnsupported:
            String(localized: "Questa cassa non supporta sconti e mance.", bundle: .module)
        case .invalidDiscount(let amount, let maximum):
            String(localized: "Sconto di \(EMMoneyFormat.testo(amount)) rifiutato: il massimo e' \(EMMoneyFormat.testo(maximum)).", bundle: .module)
        case .discountBelowAmountPaid(let paid):
            String(localized: "Lo sconto scenderebbe sotto i \(EMMoneyFormat.testo(paid)) gia' incassati.", bundle: .module)
        case .invalidTip(let amount):
            String(localized: "Mancia di \(EMMoneyFormat.testo(amount)) rifiutata: dev'essere positiva.", bundle: .module)
        case .paymentAlreadyFiscalized:
            String(localized: "Il pagamento è già legato a un documento fiscale.", bundle: .module)
        case .noPaymentToVoid:
            String(localized: "Non ci sono pagamenti da annullare.", bundle: .module)
        case .fiscalEmissionAlreadyInProgress:
            String(localized: "Emissione fiscale già in corso.", bundle: .module)
        case .electronicPaymentRecordingFailed(let reference, let reason):
            String(localized: "Pagamento elettronico approvato (rif. \(reference)) ma non registrato: \(reason)", bundle: .module)
        case .paymentDeclined(let reason):
            String(localized: "Pagamento rifiutato dal POS: \(reason)", bundle: .module)
        case .paymentCancelled:
            String(localized: "Pagamento annullato sul POS.", bundle: .module)
        case .paymentNotSent(let reason):
            String(localized: "L'importo non è arrivato al POS: \(reason)", bundle: .module)
        case .terminalPaymentPending(let attempt):
            String(localized: "Verifica il pagamento con carta da \(EMMoneyFormat.testo(attempt.amount)) prima di continuare.", bundle: .module)
        case .paymentTerminalBusy:
            String(localized: "Su questo POS c'è un pagamento da verificare, di questo conto o di un altro.", bundle: .module)
        case .fiscalDeviceMissing:
            String(localized: "Nessun registratore telematico configurato su questa postazione.", bundle: .module)
        case .fiscalOutcomeUnknown:
            String(localized: "La RT non ha risposto. Guarda se lo scontrino è uscito prima di riprovare.", bundle: .module)
        case .closingWithoutReceiptDisabled:
            String(localized: "Questa cassa non può chiudere un conto senza scontrino.", bundle: .module)
        case .lotteryNeedsElectronicPayment:
            String(localized: "Il codice lotteria vale solo da 1 euro in su, con il conto pagato tutto con carta.", bundle: .module)
        }
    }
}

public extension CheckoutBlocker {
    var displayMessage: String {
        switch self {
        case .noOutstandingAmount:
            String(localized: "Non resta nulla da incassare.", bundle: .module)
        case .paymentMethodDisabled(let method):
            String(localized: "Metodo \(method.rawValue) disabilitato su questa cassa.", bundle: .module)
        case .manualElectronicPaymentDisabled:
            String(localized: "POS manuale disabilitato su questa cassa.", bundle: .module)
        case .missingCustomer:
            String(localized: "Serve un cliente agganciato.", bundle: .module)
        case .alreadySuspended:
            String(localized: "Il conto è già in sospeso.", bundle: .module)
        case .suspendedBillsNotSupported(let scenario):
            String(localized: "I sospesi non sono abilitati per \(scenario.displayName).", bundle: .module)
        case .emptyBill:
            String(localized: "Il conto non contiene righe.", bundle: .module)
        case .invalidBill:
            String(localized: "Il conto contiene dati non validi.", bundle: .module)
        case .notFullyPaid(let amount):
            String(localized: "Mancano ancora \(EMMoneyFormat.testo(amount)).", bundle: .module)
        case .nothingToSuspend:
            String(localized: "Non c'è residuo da sospendere.", bundle: .module)
        case .noRedeemablePoints:
            String(localized: "Nessun punto riscattabile.", bundle: .module)
        case .alreadyFiscalized(let kind):
            String(localized: "Il conto ha già il documento \(kind.rawValue): non si batte due volte.", bundle: .module)
        case .needsReconciliation(let emission):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        case .terminalPaymentPending(let attempt):
            String(localized: "Verifica il pagamento con carta da \(EMMoneyFormat.testo(attempt.amount)) prima di continuare.", bundle: .module)
        case .fiscalDeviceMissing:
            String(localized: "Nessun registratore telematico configurato su questa postazione.", bundle: .module)
        case .lotteryNeedsElectronicPayment:
            String(localized: "Il codice lotteria vale solo da 1 euro in su, con il conto pagato tutto con carta.", bundle: .module)
        }
    }
}

public extension CheckoutRecoveryAction {
    var title: String {
        switch self {
        case .retryFiscalDocumentRegistration:
            String(localized: "Riprova registrazione documento", bundle: .module)
        case .retryOrderFiscalStamp:
            String(localized: "Riprova timbro ordine", bundle: .module)
        case .openFiscalDiagnostics:
            String(localized: "Apri diagnostica fiscale", bundle: .module)
        case .blockFiscalEmissionUntilReconciled:
            String(localized: "Blocca nuove emissioni", bundle: .module)
        }
    }
}

public extension CheckoutManualReviewReason {
    var displayMessage: String {
        switch self {
        case .emptyBill:
            String(localized: "Aggiungi almeno una riga al conto prima di emettere.", bundle: .module)
        case .alreadySuspended:
            String(localized: "Il conto è già sospeso: saldalo invece di sospenderlo di nuovo.", bundle: .module)
        case .noOutstandingAmount:
            String(localized: "Il conto è coperto: batti il documento invece di incassare ancora.", bundle: .module)
        case .nothingToSuspend:
            String(localized: "Il conto e gia coperto: procedi al saldo fiscale.", bundle: .module)
        case .suspendedBillsNotSupported:
            String(localized: "Chiudi la vendita con un pagamento immediato.", bundle: .module)
        case .alreadyFiscalized(let kind):
            String(localized: "Il documento \(kind.rawValue) e' gia' stato emesso: per rettificare serve un reso.", bundle: .module)
        case .missingOriginalFiscalDocument:
            String(localized: "Cerca da Documenti lo scontrino originale del sospeso prima di saldarlo.", bundle: .module)
        case .operationAlreadyInProgress:
            String(localized: "Attendi la fine dell'operazione di cassa in corso.", bundle: .module)
        case .mutationOutcomeUncertain:
            String(localized: "Riconcilia lo stato autorevole prima di ripetere l'operazione.", bundle: .module)
        case .invalidSplitWays:
            String(localized: "Scegli un numero di quote positivo.", bundle: .module)
        case .invalidPaymentAmount(let method):
            String(localized: "Inserisci un importo positivo per \(method.rawValue).", bundle: .module)
        case .cashierAdjustmentsUnsupported:
            String(localized: "Questa cassa non applica sconti ne' registra mance: correggi dal gestionale.", bundle: .module)
        case .discountBelowAmountPaid:
            String(localized: "Annulla prima un pagamento, poi riapplica lo sconto.", bundle: .module)
        case .invalidTip:
            String(localized: "Inserisci una mancia positiva.", bundle: .module)
        case .paymentReversalUnsupported:
            String(localized: "Abilita uno store che supporti l'annullo dei pagamenti o correggi dal gestionale.", bundle: .module)
        case .paymentAlreadyFiscalized:
            String(localized: "Dopo lo scontrino serve un flusso di reso o rettifica fiscale.", bundle: .module)
        case .noPaymentToVoid:
            String(localized: "Registra un pagamento prima di chiedere l'annullo.", bundle: .module)
        case .fiscalEmissionAlreadyInProgress:
            String(localized: "Attendi la conclusione dell'emissione fiscale in corso.", bundle: .module)
        case .electronicPaymentRecordingFailed:
            String(localized: "Riconcilia il pagamento POS approvato prima di continuare.", bundle: .module)
        case .noRedeemablePoints:
            String(localized: "Il cliente non ha punti riscattabili su questo conto.", bundle: .module)
        case .paymentDeclined:
            String(localized: "Riprova con la stessa carta, con un'altra o in contanti.", bundle: .module)
        case .paymentTerminalBusy:
            String(localized: "Apri il conto con il pagamento in sospeso e verificalo.", bundle: .module)
        case .fiscalDeviceMissing:
            String(localized: "Aggiungi la RT in Dispositivi, o chiudi il conto senza scontrino.", bundle: .module)
        case .fiscalOutcomeUnknown:
            String(localized: "Se lo scontrino è uscito registra il suo numero; se non è uscito, riprova.", bundle: .module)
        case .lotteryNeedsElectronicPayment:
            String(localized: "Togli il codice lotteria dallo scontrino per battere questo conto.", bundle: .module)
        }
    }
}

public extension CheckoutRepairSuggestion {
    var displayMessage: String {
        switch self {
        case .reloadSession:
            String(localized: "Ricarica il conto e riallinea lo stato della cassa.", bundle: .module)
        case .attachCustomer:
            String(localized: "Aggancia un cliente per continuare.", bundle: .module)
        case .collectOutstanding(let amount):
            String(localized: "Incassa ancora \(EMMoneyFormat.testo(amount)).", bundle: .module)
        case .reduceTenderedAmount(let method, let maximum):
            String(localized: "Riduci il pagamento \(method.rawValue) a \(EMMoneyFormat.testo(maximum)).", bundle: .module)
        case .reduceDiscount(let maximum):
            String(localized: "Riduci lo sconto a \(EMMoneyFormat.testo(maximum)).", bundle: .module)
        case .useAvailablePaymentMethods(let methods):
            String(localized: "Usa un metodo disponibile: \(methods.map(\.rawValue).joined(separator: ", ")).", bundle: .module)
        case .updatePaymentPolicy(let method):
            String(localized: "Abilita o configura il metodo \(method.rawValue) su questa cassa.", bundle: .module)
        case .configureElectronicPayment:
            String(localized: "Collega il POS o abilita la registrazione manuale autorizzata.", bundle: .module)
        case .verifyTerminalPayment:
            String(localized: "Verifica il pagamento con carta sul POS.", bundle: .module)
        case .reconcileFiscalEmission(let emission, _):
            String(localized: "Riconcilia il documento \(emission.documentNumber) prima di continuare.", bundle: .module)
        case .inspectHardware(let message):
            String(localized: "Controlla hardware: \(message).", bundle: .module)
        case .inspectRepository(let message):
            String(localized: "Controlla persistenza o rete: \(message).", bundle: .module)
        case .fixBillData:
            String(localized: "Correggi i dati del conto prima di proseguire.", bundle: .module)
        case .manualReview(let reason):
            reason.displayMessage
        }
    }
}

public extension CheckoutModel {
    /// Testo pronto per la UI, derivato dallo stato tipizzato.
    var lastError: String? { lastFailure?.displayMessage }
}

public extension CheckoutState {
    /// Messaggio dell'ultimo fallimento per la UI standard.
    var errorMessage: String? { lastFailure?.displayMessage }
}
