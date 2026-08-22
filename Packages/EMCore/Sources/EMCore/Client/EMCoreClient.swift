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
    public let integrations: Integrations
    public let reservations: Reservations
}
