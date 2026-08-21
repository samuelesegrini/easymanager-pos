/// Operational context for a checkout flow.
///
/// Use a scenario to shape package behavior around the real workflow being served.
/// Restaurants can leave bills suspended for a later balance, while quick-service and
/// retail checkouts usually need immediate settlement.
public enum CheckoutScenario: Sendable, Equatable, CaseIterable {
    /// Table-service flow with customer tabs, covers, suspended bills, and later balancing.
    case restaurant

    /// Counter-service flow optimized for immediate payment and high throughput.
    case quickService

    /// Shop or merchant flow where each sale is normally closed immediately.
    case retail

    /// Whether the scenario can park an unpaid bill for later settlement.
    nonisolated public var supportsSuspendedBills: Bool {
        switch self {
        case .restaurant:
            true
        case .quickService, .retail:
            false
        }
    }

    /// Whether the scenario naturally supports table cover charges.
    nonisolated public var supportsCoverCharge: Bool {
        switch self {
        case .restaurant:
            true
        case .quickService, .retail:
            false
        }
    }
}
