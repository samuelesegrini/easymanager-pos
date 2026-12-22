public import Foundation

/// L'esito di un pagamento elettronico.
///
/// Sta nel kit hardware e non in `EMFiscalIT`: un POS che approva o rifiuta
/// una transazione è la stessa cosa in ogni paese. Ciò che è italiano è come
/// quel pagamento finisce *sullo scontrino*, e quello vive di là.
public enum PaymentOutcome: Sendable, Equatable {
    /// Pagamento approvato; la stringa associata è il riferimento della transazione.
    case approved(reference: String)
    /// Pagamento rifiutato; la stringa associata ne spiega il motivo.
    case declined(reason: String)
    /// Pagamento annullato dall'operatore o dal cliente.
    case cancelled
    /// L'importo è partito, ma non si sa com'è finita.
    ///
    /// **Non è un rifiuto.** Il cliente può aver pagato: ripetere il pagamento
    /// rischia di addebitarlo due volte. Prima si verifica, sul terminale o con
    /// ``HardwareHub/lastPayment(on:)``.
    case uncertain(reason: String)
}

/// L'ultima operazione che un terminale ricorda di aver concluso.
public struct PaymentRecord: Sendable, Equatable {
    /// Com'è finita.
    public var outcome: PaymentOutcome
    /// Quando il gestore l'ha registrata, se il terminale lo dice.
    public var completedAt: Date?
    /// Una riga leggibile per chi deve riconoscere l'operazione.
    public var summary: String

    /// Crea il ricordo di un'operazione.
    public init(outcome: PaymentOutcome, completedAt: Date?, summary: String) {
        self.outcome = outcome
        self.completedAt = completedAt
        self.summary = summary
    }
}
