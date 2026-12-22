public import EMCoreDomain
/// The live composition root for EMCore's domain modules.
///
/// A client owns one shared live connection and exposes only domain-focused
/// modules. Host and feature code should pass these modules through their
/// feature-owned interfaces rather than constructing persistence directly.
public struct EMCoreClient: Sendable {
    public let orders: Orders
    public let menu: MenuCatalog
    public let tables: Tables
    public let kitchen: Kitchen
    public let checkout: CheckoutLedger
    public let loyalty: Loyalty
    public let inventory: Inventory
    public let workforce: Workforce
    public let station: StationSession
    public let devices: Devices
    public let onlinePayments: OnlinePayments
    public let integrations: Integrations
    public let reservations: Reservations
    public let reports: Reports
    public let cashRegister: CashRegister
    public let venue: Venue
}

public extension EMCoreClient {
    /// Builds the live domain client from explicit host configuration.
    static func live(
        configuration: EMCoreConfiguration
    ) throws(EMCoreError) -> EMCoreClient {
        try configuration.validate()
        let client = SupabaseConfig.makeClient(configuration: configuration)
        return EMCoreClient(
            orders: Orders(client: client),
            menu: MenuCatalog(client: client),
            tables: Tables(client: client),
            kitchen: Kitchen(client: client),
            checkout: CheckoutLedger(client: client),
            loyalty: Loyalty(client: client),
            inventory: Inventory(client: client),
            workforce: Workforce(client: client),
            station: StationSession(client: client),
            devices: Devices(client: client),
            onlinePayments: OnlinePayments(client: client),
            integrations: Integrations(client: client),
            reservations: Reservations(client: client),
            reports: Reports(client: client),
            cashRegister: CashRegister(client: client),
            venue: Venue(client: client)
        )
    }
}
