/// Whether a failed mutation is known not to have been sent or may have
/// committed remotely before the failure became observable.
public enum MutationDisposition: Sendable, Equatable {
    case notSent
    case mayHaveCommitted
}
