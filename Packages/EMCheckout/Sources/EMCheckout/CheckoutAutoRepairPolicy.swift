/// Backoff limits for recovery attempts performed by Checkout.
public struct CheckoutAutoRepairPolicy: Sendable, Equatable {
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

    public static let standard = CheckoutAutoRepairPolicy()
}
