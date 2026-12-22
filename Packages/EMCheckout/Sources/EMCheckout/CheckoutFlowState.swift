public import EMMoney
public import EMLoyalty

/// La fase canonica di un flusso di checkout.
///
/// Le app host possono usare questo stato per pilotare shell, toolbar,
/// telemetria, banner di recupero e navigazione senza reimplementare le regole
/// di cassa.
public enum CheckoutPhase: Sendable, Equatable {
    /// Il modello è stato creato, ma i dati dell'ordine non sono ancora caricati.
    case idle
    /// Ordine, righe, pagamenti e regole loyalty sono in caricamento.
    case loading
    /// Il conto è caricato e non è ancora stato registrato alcun pagamento.
    case ready
    /// Esiste almeno un pagamento, ma resta ancora un importo da incassare.
    case partiallyPaid(outstanding: Money)
    /// Il conto è coperto dai pagamenti, ma il documento fiscale non è ancora emesso.
    case fullyPaidNotFiscalized
    /// Un documento fiscale è in costruzione, invio alla RT o persistenza locale.
    case fiscalEmissionPending(FiscalDocumentKind)
    /// Il conto è saldato e il documento fiscale è coerente anche localmente.
    case settled(FiscalEmissionResult)
    /// Il conto è sospeso su un cliente e il documento fiscale è coerente anche localmente.
    case suspended(FiscalEmissionResult)
    /// La RT ha emesso un documento, ma un passaggio di persistenza locale va verificato.
    case needsReconciliation(FiscalEmissionResult)
    /// Chiuso senza scontrino: la vendita è da regolarizzare.
    case closedWithoutReceipt
    /// Un pagamento con carta è partito e non se ne conosce l'esito.
    case terminalPaymentPending(CheckoutTerminalAttempt)
    /// L'ultima operazione è fallita prima di raggiungere uno stato fiscale recuperabile.
    case failed(CheckoutFailure)
}

/// Un'operazione utente o di sistema eseguita durante il checkout.
public enum CheckoutOperation: Sendable, Equatable {
    /// Carica la sessione di checkout dai repository.
    case load
    /// Aggancia o stacca un cliente noto.
    case attachCustomer
    /// Risolve il codice di una tessera loyalty e aggancia il cliente corrispondente.
    case attachCard
    /// Riscatta punti loyalty come pagamento di checkout.
    case redeemPoints
    /// Registra un pagamento locale con il metodo selezionato.
    case recordPayment(CheckoutPaymentMethod)
    /// Richiede o conferma manualmente un pagamento elettronico.
    case electronicPayment
    /// Verifica un pagamento con carta dall'esito incerto.
    case verifyElectronicPayment
    /// Annulla l'ultimo pagamento non fiscalizzato.
    case voidLastPayment
    /// Applica o rimuove uno sconto manuale sull'intero conto.
    case applyDiscount
    /// Registra una mancia, che non è un pagamento del conto.
    case recordTip
    /// Emette il documento fiscale finale e chiude il conto.
    case settle
    /// Emette un documento fiscale con non riscosso e chiude il conto come sospeso.
    case suspend
    /// Chiude un conto pagato senza scontrino, da regolarizzare.
    case closeWithoutReceipt
}

/// Un comando della cassa, con i suoi argomenti.
///
/// ``CheckoutOperation`` era già mezza questa cosa: nominava i gesti ma non
/// quello che portano con sé, quindi accanto le serviva una matrice di sedici
/// closure che li trasportavano una per una — la forma che la specifica di
/// EMCore condanna in `SalaFlowModel.Dependencies`.
public enum CheckoutCommand: Sendable, Equatable {
    case load
    case attachCustomer(CustomerPoints?)
    /// Legge una tessera col lettore della schermata, non del modello.
    case scanCard
    case redeem(points: Int)
    case takeCash(Money)
    case takeRemainingCash(tendered: Money?)
    case takeElectronic(Money, manualReference: String?)
    case takeRemainingElectronic(manualReference: String?)
    case takeVoucher(value: Money, count: Int)
    /// Sceglie con quale terminale incassare.
    case selectTerminal(id: String)
    /// Chiede al POS com'è finito il pagamento in sospeso.
    case verifyTerminalPayment
    /// Chiude il pagamento in sospeso con quello che si è visto sul POS.
    case resolveTerminalPayment(CheckoutTerminalDecision)
    case voidLastPayment
    case applyDiscount(Money, reason: String?)
    case recordTip(Money)
    case settle
    case suspend
    /// Il codice lotteria, il codice fiscale o la partita IVA per lo scontrino.
    case setReceiptCustomer(CheckoutReceiptCustomer?)
    /// La RT non stampa: il conto si chiude da regolarizzare.
    case closeWithoutReceipt(reason: String)
    /// La RT ha stampato ma la cassa non ha avuto la risposta.
    case recordPrintedReceipt(documentNumber: String)
}

/// Un evento di audit compatto emesso da ``CheckoutModel``.
///
/// Il log eventi resta volutamente a livello di dominio: espone segnali utili
/// per l'integrazione senza filtrare dettagli implementativi di repository, POS
/// o RT.
public enum CheckoutEvent: Sendable, Equatable {
    /// Un'operazione è entrata nella sua sezione eseguibile.
    case operationStarted(CheckoutOperation)
    /// Il modello ha caricato una sessione completa.
    case loadSucceeded(CheckoutSession)
    /// Un cliente è stato agganciato, staccato o ripristinato da un ordine sospeso.
    case customerAttached(CustomerPoints?)
    /// Un codice tessera letto o digitato non corrisponde ad alcun cliente.
    case cardNotFound
    /// Un pagamento è stato accettato dal modello e persistito dallo store di cassa.
    case paymentRecorded(method: CheckoutPaymentMethod, amount: Money, session: CheckoutSession)
    /// Verificato che un pagamento con carta incerto non è avvenuto.
    case terminalPaymentCleared(CheckoutTerminalAttempt)
    /// Il conto è stato chiuso senza scontrino, da regolarizzare.
    case closedWithoutReceipt(Money)
    /// Un pagamento non fiscalizzato è stato annullato dallo store di cassa.
    case paymentVoided(Payment, session: CheckoutSession)
    /// Uno sconto di conto è stato applicato o rimosso: l'imponibile è cambiato.
    case discountApplied(Money, session: CheckoutSession)
    /// Una mancia è stata registrata. Non muove il residuo: non paga il conto.
    case tipRecorded(Money, session: CheckoutSession)
    /// Un pagamento in contanti ha generato resto da consegnare.
    case changeDue(Money)
    /// L'emissione fiscale è iniziata per il tipo di documento richiesto.
    case fiscalEmissionStarted(FiscalDocumentKind)
    /// L'emissione fiscale si è conclusa con un esito della RT.
    case fiscalEmissionSucceeded(FiscalEmissionResult)
    /// L'emissione fiscale ha raggiunto la RT, ma lo stato locale richiede riconciliazione.
    case reconciliationRequired(FiscalEmissionResult)
    /// Un'operazione è fallita con un errore tipizzato di checkout.
    case operationFailed(operation: CheckoutOperation, failure: CheckoutFailure)
    /// Il modello è entrato in una nuova fase canonica.
    case phaseChanged(CheckoutPhase)
    /// Un recupero automatico sicuro è stato tentato.
    case repairAttempted(CheckoutRepairSuggestion, attempt: Int)
    /// Un recupero automatico ha ripristinato uno stato verificato.
    case repairSucceeded(CheckoutRepairSuggestion, attempts: Int)
    /// Il budget di recupero automatico è terminato senza verifica positiva.
    case repairExhausted(CheckoutRepairSuggestion, attempts: Int)
    /// Un recupero protetto è rimasto sotto controllo dell'operatore.
    case protectedRepairDeferred(CheckoutRepairSuggestion)
}

/// Deriva la fase canonica di checkout da uno snapshot immutabile della sessione.
///
/// Usa questo helper quando l'app host ha una ``CheckoutSession`` ma non
/// un'istanza viva di ``CheckoutModel``, per esempio in test, diagnostica o
/// strumenti di recupero offline.
func checkoutPhase(
    for session: CheckoutSession,
    lastFiscalEmission: FiscalEmissionResult? = nil
) -> CheckoutPhase {
    if let lastFiscalEmission {
        if lastFiscalEmission.needsReconciliation {
            return .needsReconciliation(lastFiscalEmission)
        }
        // Uno `scontrino` su un conto sospeso non è una chiusura: è il documento
        // con il non riscosso. La chiusura arriva dopo, col documento di saldo.
        if lastFiscalEmission.kind == .scontrino && session.isSuspended {
            return .suspended(lastFiscalEmission)
        }
        return .settled(lastFiscalEmission)
    }

    if let attempt = session.pendingTerminalPayment {
        return .terminalPaymentPending(attempt)
    }

    if session.emittedFiscalKinds.contains(.emergenza) {
        return .closedWithoutReceipt
    }

    if session.outstanding <= .zero {
        return .fullyPaidNotFiscalized
    }

    if session.payments.isEmpty {
        return .ready
    }

    return .partiallyPaid(outstanding: session.outstanding)
}
