public import Foundation
public import EMCoreDomain
public import EMHardwareKit
public import EMFiscalIT

public struct CheckoutStores: Sendable {
    public let bills: any CheckoutOrderDataStore
    public let payments: any CheckoutCashierAdjustmentDataStore
    public let loyalty: any CheckoutLoyaltyDataStore

    public init(
        bills: any CheckoutOrderDataStore,
        payments: any CheckoutCashierAdjustmentDataStore,
        loyalty: any CheckoutLoyaltyDataStore
    ) {
        self.bills = bills
        self.payments = payments
        self.loyalty = loyalty
    }

    /// Le tre superfici sopra i moduli di dominio di EMCore.
    public static func emCore(
        orders: Orders,
        ledger: CheckoutLedger,
        loyalty: Loyalty
    ) -> CheckoutStores {
        CheckoutStores(
            bills: EMCoreCheckoutOrderData(orders: orders),
            payments: EMCoreCheckoutPaymentData(checkout: ledger),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: loyalty)
        )
    }

    /// Costruisce il modello di cassa per un conto.
    ///
    /// È qui perché il costruttore a otto argomenti è un dettaglio della cassa:
    /// ogni schermata che incassa lo ripeteva identico.
    @MainActor
    public func model(
        orderID: UUID,
        staffID: UUID?,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?,
        configuration: CheckoutConfiguration = .standard
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: orderID,
            staffId: staffID,
            orders: bills,
            checkout: payments,
            loyalty: loyalty,
            fiscal: fiscal,
            terminal: terminal,
            configuration: configuration
        )
    }
}
