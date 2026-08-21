public import Foundation

/// Production policy for a checkout session.
///
/// Keep installation-specific rules here instead of baking them into the view or
/// model. The default preserves the original Italian restaurant behavior.
public struct CheckoutConfiguration: Sendable, Equatable {
    /// Fiscal department and VAT mapping used when building RT documents.
    public let fiscalProfile: FiscalProfile
    /// Maximum number of meal vouchers the standard UI lets the cashier enter.
    public let maximumVoucherCount: Int

    nonisolated public init(
        fiscalProfile: FiscalProfile = .italianRestaurant,
        maximumVoucherCount: Int = 20
    ) {
        self.fiscalProfile = fiscalProfile
        self.maximumVoucherCount = max(1, maximumVoucherCount)
    }

    nonisolated public static let standard = CheckoutConfiguration()
}
