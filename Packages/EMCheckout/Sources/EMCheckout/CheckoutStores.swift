public import Foundation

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

    /// Costruisce il modello di cassa per un conto.
    ///
    /// È qui perché il costruttore a otto argomenti è un dettaglio della cassa:
    /// ogni schermata che incassa lo ripeteva identico.
    @MainActor
    public func model(
        orderID: UUID,
        staffID: UUID?,
        fiscal: any CheckoutFiscalIssuing,
        terminals: [any CheckoutPaymentAuthorizing],
        configuration: CheckoutConfiguration = .standard
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: orderID,
            staffId: staffID,
            orders: bills,
            checkout: payments,
            loyalty: loyalty,
            fiscal: fiscal,
            terminals: terminals,
            configuration: configuration
        )
    }

    /// Costruisce il modello di cassa per un conto, con un terminale solo o nessuno.
    @MainActor
    public func model(
        orderID: UUID,
        staffID: UUID?,
        fiscal: any CheckoutFiscalIssuing,
        terminal: (any CheckoutPaymentAuthorizing)?,
        configuration: CheckoutConfiguration = .standard
    ) -> CheckoutModel {
        model(
            orderID: orderID, staffID: staffID, fiscal: fiscal,
            terminals: terminal.map { [$0] } ?? [], configuration: configuration
        )
    }
}
