public import EMCoreDomain

/// Regole di orchestrazione per raccomandazioni e recuperi automatici.
///
/// Questa policy controlla il comportamento dinamico del checkout senza spostare
/// decisioni operative nella UI. I recuperi automatici restano limitati alle
/// azioni dichiarate sicure da `CheckoutRepairSuggestion.isSafeToAutoAttempt`,
/// che è interno al pacchetto: come link simbolo DocC non lo risolve, quindi qui
/// va scritto come codice.
public struct CheckoutOrchestrationPolicy: Sendable, Equatable {
    /// Preferenza usata quando più chiusure operative sono possibili.
    public let completionPreference: CheckoutCompletionPreference

    /// Indica se il modello può tentare recuperi sicuri quando l'app lo richiede.
    public let automaticallyAttemptsSafeRepairs: Bool

    /// Retry budget used only for repairs classified as automatic.
    public let autoRepairPolicy: AutoRepairPolicy

    public init(
        completionPreference: CheckoutCompletionPreference = .settleImmediately,
        automaticallyAttemptsSafeRepairs: Bool = true,
        autoRepairPolicy: AutoRepairPolicy = .standard
    ) {
        self.completionPreference = completionPreference
        self.automaticallyAttemptsSafeRepairs = automaticallyAttemptsSafeRepairs
        self.autoRepairPolicy = autoRepairPolicy
    }

    /// Policy predefinita, uguale per ogni scenario.
    ///
    /// Prendeva uno scenario e faceva uno `switch` a tre casi che restituiva lo
    /// stesso valore per tutti e tre: non era un ramo, era la forma di un ramo.
    /// Chi vuole proporre il sospeso invece del saldo immediato passa
    /// ``suspensionPreferred``, che è il modo esplicito di dirlo.
    public static let standard = CheckoutOrchestrationPolicy(
        completionPreference: .settleImmediately,
        automaticallyAttemptsSafeRepairs: true
    )

    /// Policy per ristoranti che preferiscono proporre il sospeso quando possibile.
    public static let suspensionPreferred = CheckoutOrchestrationPolicy(
        completionPreference: .suspendWhenPossible,
        automaticallyAttemptsSafeRepairs: true
    )

}
