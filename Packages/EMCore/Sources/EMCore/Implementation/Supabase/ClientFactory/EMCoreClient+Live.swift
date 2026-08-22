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
            integrations: Integrations(client: client),
            reservations: Reservations(client: client)
        )
    }
}
