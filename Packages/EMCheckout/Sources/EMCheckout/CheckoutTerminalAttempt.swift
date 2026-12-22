public import EMMoney
public import Foundation

/// Un pagamento mandato al POS di cui non si conosce ancora l'esito.
///
/// Finché ne esiste uno il conto è fermo: il cliente può aver già pagato, e
/// qualunque altro incasso rischia di essere il secondo.
public struct CheckoutTerminalAttempt: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let orderID: UUID
    public let amount: Money
    /// Il terminale a cui è stato mandato, come lo identifica il driver.
    public let terminalID: String
    public let startedAt: Date
    /// Il riferimento, quando il terminale ha approvato ma l'incasso non si è
    /// registrato. Con un riferimento non c'è niente da verificare: c'è solo da
    /// riprovare a scrivere.
    public let reference: String?
    /// Che cosa è andato storto, per la diagnostica.
    public let detail: String?

    public init(
        id: UUID,
        orderID: UUID,
        amount: Money,
        terminalID: String,
        startedAt: Date,
        reference: String? = nil,
        detail: String? = nil
    ) {
        self.id = id
        self.orderID = orderID
        self.amount = amount
        self.terminalID = terminalID
        self.startedAt = startedAt
        self.reference = reference
        self.detail = detail
    }

    func updated(reference: String?, detail: String?) -> CheckoutTerminalAttempt {
        CheckoutTerminalAttempt(
            id: id, orderID: orderID, amount: amount, terminalID: terminalID,
            startedAt: startedAt, reference: reference ?? self.reference, detail: detail
        )
    }
}

/// Com'è finito un ``CheckoutTerminalAttempt``.
public enum CheckoutTerminalResolution: Sendable, Equatable {
    /// Il cliente ha pagato: chiude il tentativo **e** registra l'incasso.
    case approved(reference: String?)
    case declined(reason: String)
    case cancelled
    /// L'importo non è mai arrivato al terminale.
    case notSent(reason: String)
    /// Una persona ha verificato che il cliente non ha pagato.
    case notPaid
    /// Non si sa ancora; con un riferimento, è approvato ma non registrato.
    case uncertain(reference: String?, reason: String)
}

/// L'ultima operazione che il terminale ricorda.
public struct CheckoutTerminalRecord: Sendable, Equatable {
    public let authorization: CheckoutPaymentAuthorization
    public let completedAt: Date?
    /// Una riga per riconoscere l'operazione sullo scontrino del POS.
    public let summary: String

    public init(
        authorization: CheckoutPaymentAuthorization,
        completedAt: Date?,
        summary: String
    ) {
        self.authorization = authorization
        self.completedAt = completedAt
        self.summary = summary
    }
}

/// Che cosa ha detto il terminale quando gli si è chiesto dell'ultimo pagamento,
/// se la risposta non basta a decidere da sola.
///
/// I protocolli dei POS riportano l'ultima operazione **senza l'importo**: un
/// «approvato» che non cade nei minuti del tentativo può essere di un altro
/// cliente. In quel caso decide una persona, con lo scontrino del POS in mano.
public enum CheckoutTerminalFinding: Sendable, Equatable {
    /// Il terminale non risponde, o non sa rispondere a questa domanda.
    case unavailable(String?)
    /// Non ricorda nessuna operazione.
    case nothingRecorded
    /// L'ultima operazione approvata è un'altra, o non si può dire che sia questa.
    case otherApproved(summary: String)
    /// L'ultima operazione è stata rifiutata.
    case lastDeclined(summary: String)
}

/// Quello che una persona ha verificato sul terminale.
public enum CheckoutTerminalDecision: Sendable, Equatable {
    case paid(reference: String?)
    case notPaid
}

/// L'operazione ricordata dal terminale è *questo* tentativo?
///
/// Il terminale registra ora e minuto. Si accetta solo un'approvazione caduta
/// dal minuto dell'invio in poi ed entro cinque: più larga, la finestra
/// prenderebbe il pagamento del cliente dopo, battuto a mano sul POS.
func terminalRecordMatches(
    _ record: CheckoutTerminalRecord,
    attempt: CheckoutTerminalAttempt
) -> Bool {
    guard case .approved = record.authorization, let completedAt = record.completedAt else {
        return false
    }
    let start = (attempt.startedAt.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60
    let elapsed = completedAt.timeIntervalSinceReferenceDate - start
    return elapsed >= 0 && elapsed <= 5 * 60
}

/// Uno dei terminali fra cui il cassiere sceglie.
public struct CheckoutTerminalChoice: Sendable, Equatable, Identifiable {
    /// L'identità del terminale, la stessa di ``CheckoutTerminalAttempt/terminalID``.
    public let id: String
    /// Il nome da mostrare: «Carte», «Satispay».
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}
