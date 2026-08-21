/// Regole di orchestrazione per raccomandazioni e recuperi automatici.
///
/// Questa policy controlla il comportamento dinamico del checkout senza spostare
/// decisioni operative nella UI. I recuperi automatici restano limitati alle
/// azioni dichiarate sicure da ``CheckoutRepairSuggestion/isSafeToAutoAttempt``.
public struct CheckoutOrchestrationPolicy: Sendable, Equatable {
    /// Preferenza usata quando più chiusure operative sono possibili.
    public let completionPreference: CheckoutCompletionPreference

    /// Indica se il modello può tentare recuperi sicuri quando l'app lo richiede.
    public let automaticallyAttemptsSafeRepairs: Bool

    nonisolated public init(
        completionPreference: CheckoutCompletionPreference = .settleImmediately,
        automaticallyAttemptsSafeRepairs: Bool = true
    ) {
        self.completionPreference = completionPreference
        self.automaticallyAttemptsSafeRepairs = automaticallyAttemptsSafeRepairs
    }

    /// Policy predefinita per lo scenario operativo.
    nonisolated public static func standard(for scenario: CheckoutScenario) -> CheckoutOrchestrationPolicy {
        switch scenario {
        case .restaurant, .quickService, .retail:
            CheckoutOrchestrationPolicy(
                completionPreference: .settleImmediately,
                automaticallyAttemptsSafeRepairs: true
            )
        }
    }

    /// Policy per ristoranti che preferiscono proporre il sospeso quando possibile.
    nonisolated public static let suspensionPreferred = CheckoutOrchestrationPolicy(
        completionPreference: .suspendWhenPossible,
        automaticallyAttemptsSafeRepairs: true
    )

    nonisolated public static func == (
        lhs: CheckoutOrchestrationPolicy,
        rhs: CheckoutOrchestrationPolicy
    ) -> Bool {
        lhs.completionPreference == rhs.completionPreference &&
        lhs.automaticallyAttemptsSafeRepairs == rhs.automaticallyAttemptsSafeRepairs
    }
}
