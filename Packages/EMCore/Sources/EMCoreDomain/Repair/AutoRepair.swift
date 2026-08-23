public enum RepairSafety: Sendable, Equatable {
    case automatic
    case confirmationRequired
    case manual
}

public struct AutoRepairPolicy: Sendable, Equatable {
    public let maximumImmediateAttempts: Int
    public let initialDelay: Duration
    public let maximumDelay: Duration

    public init(
        maximumImmediateAttempts: Int = 3,
        initialDelay: Duration = .milliseconds(250),
        maximumDelay: Duration = .seconds(4)
    ) {
        self.maximumImmediateAttempts = max(0, maximumImmediateAttempts)
        self.initialDelay = max(.zero, initialDelay)
        self.maximumDelay = max(self.initialDelay, maximumDelay)
    }

    public static let standard = AutoRepairPolicy()
}

public enum EMCoreRepair: Sendable, Equatable {
    case none
    case retry
    case refreshSession
    case waitForConnectivity
    case reconnectObservation
    case reconfigure
    case manualReview
}

public extension EMCoreError {
    var suggestedRepair: EMCoreRepair {
        switch self {
        case .cancelled:
            .none
        case .configuration:
            .reconfigure
        case .unauthenticated:
            .refreshSession
        case .connectivity:
            .waitForConnectivity
        case .forbidden, .validation, .notFound, .conflict, .invalidResponse, .backend:
            .manualReview
        }
    }
}

package enum RepairBackoff {
    package static func jitter(_ duration: Duration) -> Duration {
        guard duration > .zero else { return .zero }
        let components = duration.components
        let milliseconds = components.seconds * 1_000
            + components.attoseconds / 1_000_000_000_000_000
        guard milliseconds > 0 else { return duration }
        let percentage = Int64.random(in: -20 ... 20)
        return .milliseconds(max(1, milliseconds + milliseconds * percentage / 100))
    }
}
