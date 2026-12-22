internal import EMCoreDomain
internal import Foundation

public extension EMCoreClient {
    /// Un client che non raggiunge niente, e lo dice sempre allo stesso modo.
    ///
    /// Serve alle preview e ai test dell'host: costruirlo non chiede
    /// configurazione, non apre connessioni e non dipende dal DNS. Ogni
    /// operazione fallisce con ``EMCoreError/connectivity(_:)`` e disposizione
    /// ``MutationDisposition/notSent`` — nessuna mutazione è mai partita — e
    /// ogni osservazione emette un solo aggiornamento `stale`.
    ///
    /// Non è un secondo backend: è l'assenza di backend, scritta una volta sola
    /// invece che reinventata in ogni host.
    static var unavailable: EMCoreClient { EMCoreClient(backend: ScriptedBackend()) }
}

extension EMCoreClient {
    /// Costruisce un client su un backend scritto a mano.
    ///
    /// `package`: lo usano i test del pacchetto e il prodotto `EMCoreTesting`.
    /// L'interfaccia pubblica continua a conoscere solo ``live(configuration:)``
    /// e ``unavailable``.
    package init(backend: ScriptedBackend) {
        self.init(
            orders: Orders(backend: backend),
            menu: MenuCatalog(backend: backend),
            tables: Tables(backend: backend),
            kitchen: Kitchen(backend: backend),
            checkout: CheckoutLedger(backend: backend),
            loyalty: Loyalty(backend: backend),
            inventory: Inventory(backend: backend),
            workforce: Workforce(backend: backend),
            station: StationSession(backend: backend),
            devices: Devices(backend: backend),
            onlinePayments: OnlinePayments(backend: backend),
            integrations: Integrations(backend: backend),
            reservations: Reservations(backend: backend),
            reports: Reports(backend: backend),
            cashRegister: CashRegister(backend: backend),
            venue: Venue(backend: backend)
        )
    }
}
