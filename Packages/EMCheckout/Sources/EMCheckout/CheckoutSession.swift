public import EMMoney
public import EMLoyalty

/// Uno snapshot immutabile dello stato corrente della cassa.
public struct CheckoutSession: Sendable, Equatable {
    public let bill: Bill
    public let payments: [Payment]
    public let customer: CustomerPoints?
    public let outstanding: Money
    public let isSuspended: Bool
    /// I tipi di documento fiscale già emessi per questo ordine.
    ///
    /// Un ordine non può ricevere due volte lo stesso documento: è questo insieme
    /// a impedire che un conto già saldato venga battuto una seconda volta sulla
    /// RT, anche quando il modello viene ricostruito da zero e non ricorda
    /// l'emissione precedente.
    public let emittedFiscalKinds: Set<FiscalDocumentKind>
    /// Un pagamento con carta di cui non si sa l'esito.
    public let pendingTerminalPayment: CheckoutTerminalAttempt?

    public init(
        bill: Bill,
        payments: [Payment],
        customer: CustomerPoints?,
        outstanding: Money,
        isSuspended: Bool,
        emittedFiscalKinds: Set<FiscalDocumentKind> = [],
        pendingTerminalPayment: CheckoutTerminalAttempt? = nil
    ) {
        self.bill = bill
        self.payments = payments
        self.customer = customer
        self.outstanding = outstanding
        self.isSuspended = isSuspended
        self.emittedFiscalKinds = emittedFiscalKinds
        self.pendingTerminalPayment = pendingTerminalPayment
    }

    /// Il documento che chiuderebbe l'incasso corrente: uno scontrino di vendita,
    /// oppure il documento di saldo se il conto era stato lasciato in sospeso.
    public var settlementFiscalKind: FiscalDocumentKind {
        settlementFiscalDocumentKind(isSuspended: isSuspended)
    }

    /// `true` quando il documento che chiuderebbe l'incasso è già stato emesso,
    /// o quando la vendita è già stata chiusa in emergenza.
    public var isSettlementFiscalized: Bool {
        emittedFiscalKinds.contains(settlementFiscalKind)
            || emittedFiscalKinds.contains(.emergenza)
    }

    /// `true` quando la vendita è già stata registrata sulla RT, quindi il conto
    /// non può essere lasciato in sospeso una seconda volta.
    public var isSaleFiscalized: Bool {
        emittedFiscalKinds.contains(.scontrino) || emittedFiscalKinds.contains(.emergenza)
    }
}

/// Il risultato osservabile di un'operazione di checkout che muta la sessione.
public enum CheckoutActionResult: Sendable, Equatable {
    /// L'operazione è riuscita e ha restituito lo snapshot aggiornato della sessione.
    case succeeded(CheckoutSession)
    /// L'operazione è fallita con un errore di checkout tipizzato.
    case failed(CheckoutFailure)
}
