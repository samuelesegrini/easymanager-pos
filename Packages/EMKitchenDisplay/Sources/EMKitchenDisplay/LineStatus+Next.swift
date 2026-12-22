
public extension OrderLineStatus {
    /// Lo stato successivo con un tap al passe: `inviata → in preparazione → pronta
    /// → servita`. `servita` è il capolinea e toglie la riga dalla board.
    ///
    /// Lo schema non ha uno stato "ritirata al passe" separato: qui `pronta → servita`
    /// vale come ritiro, l'unico modo per liberare la board di una riga fatta.
    /// - Returns: Il prossimo stato, o `nil` se è già `servita`.
    var next: OrderLineStatus? {
        switch self {
        case .inviata: .inPreparazione
        case .inPreparazione: .pronta
        case .pronta: .servita
        case .servita: nil
        }
    }

    /// Lo stato da cui si arriva con un tap: è dove torna una riga segnata per
    /// errore.
    /// - Returns: Lo stato precedente, o `nil` se la riga è appena `inviata`.
    var previous: OrderLineStatus? {
        Self.allCases.first { $0.next == self }
    }
}
