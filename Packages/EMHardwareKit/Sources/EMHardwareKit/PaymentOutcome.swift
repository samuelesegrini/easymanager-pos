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
}
