import Foundation
import EMCheckout
import EMCore
import EMCoreDomain
import EMFiscalIT
import EMFloorPlan
import EMHardwareKit
import EMInventory
import EMKitchenDisplay
import EMLoyalty
import EMOrderTaking
import EMReservations

/// La sessione di postazione vista da ``AppModel``.
///
/// L'app non ha bisogno di sapere che dietro c'è EMCore: le servono quattro
/// gesti — ripristina, accredita, verifica il PIN, salva gli avvisi. Averli
/// dietro un protocollo è ciò che permette a un test di guidare le fasi senza
/// un backend.
///
/// Fallisce con ``AdminDataFailure`` come ogni altra superficie posseduta
/// dall'app. Con un `throws` nudo il chiamante riceveva un `any Error` e
/// finiva a stamparne `localizedDescription`: cioè `EMCoreError` tradotto da
/// NSError, in inglese, davanti a chi gestisce il locale.
protocol AppSession: Sendable {
    func restore() async throws(AdminDataFailure) -> Station
    func configure(
        _ credentials: StationCredentials
    ) async throws(AdminDataFailure) -> Station
    func verifyPIN(staffID: UUID, pin: String) async throws(AdminDataFailure) -> Bool
    /// Chiude il turno lato server: dalla 00036 il PIN ne apre uno.
    func endShift() async throws(AdminDataFailure)
    /// La versione più vecchia dell'app che il database regge.
    func minimumAppVersion() async throws(AdminDataFailure) -> AppVersion
    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(AdminDataFailure)
}

/// La postazione di EMCore, tradotta al confine dell'app come tutte le altre.
struct EMCoreAppSession: AppSession {
    let session: StationSession

    func restore() async throws(AdminDataFailure) -> Station {
        try await admin { try await session.restore() }
    }

    func configure(
        _ credentials: StationCredentials
    ) async throws(AdminDataFailure) -> Station {
        try await admin { try await session.configure(credentials) }
    }

    func verifyPIN(staffID: UUID, pin: String) async throws(AdminDataFailure) -> Bool {
        try await admin { try await session.verifyPIN(staffID: staffID, pin: pin) }
    }

    func endShift() async throws(AdminDataFailure) {
        try await admin { try await session.endShift() }
    }

    func minimumAppVersion() async throws(AdminDataFailure) -> AppVersion {
        try await admin { try await session.minimumAppVersion() }
    }

    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(AdminDataFailure) {
        try await admin {
            try await session.updateFeedback(
                soundEnabled: soundEnabled,
                hapticsEnabled: hapticsEnabled,
                volume: volume
            )
        }
    }
}

/// Le dipendenze strette che l'app consegna alla presentazione.
///
/// È l'unico posto del target applicazione che vede un ``EMCoreClient``: da qui
/// in poi ogni schermata riceve il singolo modulo di dominio — o l'interfaccia
/// del pacchetto — che usa davvero. Una vista che tiene l'intero client non si
/// può disegnare in una preview né guidare da un test.
struct AppData: Sendable {
    // Superfici possedute dall'app, per le schermate che l'app possiede da sé.
    // Non hanno un pacchetto proprio, quindi il proprietario dell'interfaccia
    // è l'app: è ciò che permette a una preview di mostrarle piene e a un test
    // di guidarne il flusso senza un backend.
    let menuAdmin: any MenuAdminData
    let floor: any FloorAdminData
    let hardware: any HardwareAdminData
    let staff: any WorkforceAdminData
    let fiscalDocuments: any FiscalDocumentData
    let register: any RegisterData
    let recipes: any RecipeData
    let integrationLog: any IntegrationLogData
    let reports: any ReportData
    let actionLog: any ActionLogData
    let reservationCapacity: any ReservationCapacityData
    let bookingRules: any BookingRulesData
    let primaNota: any PrimaNotaData
    let preconto: any PrecontoData
    let regolarizzazione: any RegolarizzazioneData

    // Interfacce possedute dai pacchetti, già adattate su EMCore.
    let checkout: CheckoutStores
    let orderTaking: OrderTakingStores
    let floorPlan: any FloorPlanData
    let kitchen: any KitchenData
    let inventory: any InventoryData
    let loyalty: any LoyaltyData
    let reservations: any ReservationsData

    /// Costruisce le dipendenze da un client vivo. Resta interno al target:
    /// il client non attraversa questa funzione.
    ///
    /// Le superfici dell'app hanno un default vivo e restano sostituibili: è ciò
    /// che permette a una preview di mostrarle piene senza toccare la rete.
    init(
        client: EMCoreClient,
        menuAdmin: (any MenuAdminData)? = nil,
        floor: (any FloorAdminData)? = nil,
        hardware: (any HardwareAdminData)? = nil,
        staff: (any WorkforceAdminData)? = nil,
        fiscalDocuments: (any FiscalDocumentData)? = nil,
        register: (any RegisterData)? = nil,
        recipes: (any RecipeData)? = nil,
        integrationLog: (any IntegrationLogData)? = nil,
        reports: (any ReportData)? = nil,
        actionLog: (any ActionLogData)? = nil,
        reservationCapacity: (any ReservationCapacityData)? = nil,
        bookingRules: (any BookingRulesData)? = nil,
        primaNota: (any PrimaNotaData)? = nil,
        preconto: (any PrecontoData)? = nil,
        regolarizzazione: (any RegolarizzazioneData)? = nil,
        cache: (any LocalCache)? = nil
    ) {
        self.menuAdmin = menuAdmin ?? EMCoreMenuAdminData(menu: client.menu)
        self.floor = floor ?? EMCoreFloorAdminData(tables: client.tables, menu: client.menu)
        self.hardware = hardware ?? EMCoreHardwareAdminData(
            devices: client.devices, online: EMCorePagamentiOnlineData(payments: client.onlinePayments))
        let workforce = staff ?? EMCoreWorkforceAdminData(workforce: client.workforce)
        self.staff = cache.map { CachedWorkforce(base: workforce, cache: $0) } ?? workforce
        self.fiscalDocuments = fiscalDocuments ?? EMCoreFiscalDocumentData(ledger: client.checkout)
        self.register = register ?? EMCoreRegisterData(orders: client.orders, loyalty: client.loyalty)
        self.recipes = recipes ?? EMCoreRecipeData(inventory: client.inventory)
        self.integrationLog = integrationLog ?? EMCoreIntegrationLogData(integrations: client.integrations)
        self.reports = reports ?? EMCoreReportData(reports: client.reports)
        self.actionLog = actionLog ?? EMCoreActionLogData(workforce: client.workforce)
        self.reservationCapacity = reservationCapacity
            ?? EMCoreReservationCapacityData(reservations: client.reservations)
        self.bookingRules = bookingRules ?? EMCoreBookingRulesData(reservations: client.reservations)
        self.primaNota = primaNota ?? EMCorePrimaNotaData(cassa: client.cashRegister)
        self.preconto = preconto ?? EMCorePrecontoData(orders: client.orders, venue: client.venue)
        self.regolarizzazione = regolarizzazione ?? EMCoreRegolarizzazioneData(ledger: client.checkout)
        checkout = .emCore(
            orders: client.orders,
            ledger: client.checkout,
            loyalty: client.loyalty
        )
        // Con una copia locale la sala si disegna anche senza rete; senza
        // (preview, test, intent) si legge e basta.
        let ordering = OrderTakingStores.emCore(menu: client.menu, orders: client.orders)
        let floorPlan = EMCoreFloorPlanData(tables: client.tables)
        if let cache {
            orderTaking = OrderTakingStores(
                catalog: CachedOrderCatalog(base: ordering.catalog, cache: cache),
                session: ordering.session)
            self.floorPlan = CachedFloorPlan(base: floorPlan, cache: cache)
        } else {
            orderTaking = ordering
            self.floorPlan = floorPlan
        }
        kitchen = EMCoreKitchenData(kitchen: client.kitchen)
        inventory = EMCoreInventoryData(inventory: client.inventory)
        loyalty = EMCoreLoyaltyData(loyalty: client.loyalty)
        reservations = EMCoreReservationsData(reservations: client.reservations)
    }

    /// Compone le dipendenze da una configurazione esplicita.
    ///
    /// È la funzione che usano sia l'app sia gli App Intent: nessuno dei due
    /// condivide un client di processo con l'altro.
    static func live(
        configuration: EMCoreConfiguration = EMCoreHostConfiguration.resolve()
    ) throws(EMCoreError) -> AppData {
        AppData(client: try EMCoreClient.live(configuration: configuration))
    }
}

/// La composizione di un App Intent.
///
/// Un intent gira fuori dall'app, in un processo che può non averla mai aperta:
/// costruisce il proprio client dalla stessa configurazione dell'host e ne
/// prende il **solo** modulo che gli serve. Niente client di processo condiviso,
/// e niente adapter di feature costruiti per una domanda a cui rispondono in
/// una riga.
enum IntentData {
    static func menu() throws(EMCoreError) -> MenuCatalog { try client().menu }
    static func orders() throws(EMCoreError) -> Orders { try client().orders }
    static func tables() throws(EMCoreError) -> Tables { try client().tables }

    private static func client() throws(EMCoreError) -> EMCoreClient {
        try EMCoreClient.live(configuration: EMCoreHostConfiguration.resolve())
    }
}

extension OrderDelivery {
    /// La consegna durevole dell'app, con la coda su disco che sopravvive al
    /// processo.
    static func live(orders: Orders) -> OrderDelivery {
        OrderDelivery(
            outbox: FileOrderOutbox(
                directory: URL.applicationSupportDirectory
                    .appending(path: "EasyManager", directoryHint: .isDirectory)
                    .appending(path: "pending-orders", directoryHint: .isDirectory)
            ),
            transport: EMCoreOrderTransport(orders: orders)
        )
    }
}

#if DEBUG
/// Sessione di postazione per preview e test: risponde senza rete.
struct PreviewStationSession: AppSession {
    var station: Station = .previewCassa
    var failure: AdminDataFailure?
    var minimumVersion = AppVersion(major: 0, minor: 7, patch: 0)

    private func guardFailure() throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func restore() async throws(AdminDataFailure) -> Station {
        try guardFailure()
        return station
    }

    func configure(
        _ credentials: StationCredentials
    ) async throws(AdminDataFailure) -> Station {
        try guardFailure()
        return station
    }

    func verifyPIN(staffID: UUID, pin: String) async throws(AdminDataFailure) -> Bool {
        try guardFailure()
        return true
    }

    func endShift() async throws(AdminDataFailure) {
        try guardFailure()
    }

    func minimumAppVersion() async throws(AdminDataFailure) -> AppVersion {
        try guardFailure()
        return minimumVersion
    }

    func updateFeedback(
        soundEnabled: Bool, hapticsEnabled: Bool, volume: Int
    ) async throws(AdminDataFailure) {
        try guardFailure()
    }
}

extension AppData {
    /// Dipendenze deterministiche: nessuna configurazione, nessuna connessione.
    ///
    /// Le superfici che l'app possiede rispondono con le fixture di EMCore, così
    /// le schermate di amministrazione si disegnano piene. Il resto passa dal
    /// client non raggiungibile, che è lo stato vero quando il backend non c'è.
    static var preview: AppData {
        AppData(
            client: .unavailable,
            menuAdmin: PreviewMenuAdminData(),
            floor: PreviewFloorAdminData(),
            hardware: PreviewHardwareAdminData(),
            staff: PreviewWorkforceAdminData(),
            fiscalDocuments: PreviewFiscalDocumentData(),
            register: PreviewRegisterData(),
            recipes: PreviewRecipeData(),
            integrationLog: PreviewIntegrationLogData(),
            reports: PreviewReportData(),
            actionLog: PreviewActionLogData(),
            reservationCapacity: PreviewReservationCapacityData(),
            bookingRules: PreviewBookingRulesData(),
            primaNota: PreviewPrimaNotaData(),
            preconto: PreviewPrecontoData(),
            regolarizzazione: PreviewRegolarizzazioneData()
        )
    }

    /// Le stesse dipendenze, ma con le superfici dell'app che falliscono: serve
    /// a disegnare — e a provare — come una schermata dice che non ha i dati.
    static func preview(failing failure: AdminDataFailure) -> AppData {
        AppData(
            client: .unavailable,
            menuAdmin: PreviewMenuAdminData(failure: failure),
            floor: PreviewFloorAdminData(failure: failure),
            hardware: PreviewHardwareAdminData(failure: failure),
            staff: PreviewWorkforceAdminData(failure: failure),
            fiscalDocuments: PreviewFiscalDocumentData(failure: failure),
            register: PreviewRegisterData(failure: failure),
            recipes: PreviewRecipeData(failure: failure),
            integrationLog: PreviewIntegrationLogData(failure: failure),
            reports: PreviewReportData(failure: failure),
            actionLog: PreviewActionLogData(failure: failure),
            reservationCapacity: PreviewReservationCapacityData(failure: failure),
            bookingRules: PreviewBookingRulesData(failure: failure),
            primaNota: PreviewPrimaNotaData(failure: failure),
            preconto: PreviewPrecontoData(failure: failure),
            regolarizzazione: PreviewRegolarizzazioneData(failure: failure)
        )
    }
}

/// Coda in memoria: le preview e i test non toccano il disco dell'utente.
actor PreviewOrderOutbox: OrderOutbox {
    private var intents: [OrderSubmissionIntent] = []

    func persist(_ intent: OrderSubmissionIntent) throws(OrderOutboxFailure) {
        intents.removeAll { $0.id == intent.id }
        intents.append(intent)
    }

    func remove(id: UUID) throws(OrderOutboxFailure) {
        intents.removeAll { $0.id == id }
    }

    func quarantine(id: UUID, diagnosticCode: String) throws(OrderOutboxFailure) {
        intents.removeAll { $0.id == id }
    }

    func load() throws(OrderOutboxFailure) -> OrderOutboxLoad {
        OrderOutboxLoad(intents: intents, incidents: [])
    }
}

/// Trasporto che non parte: l'invio resta in coda, che è l'esito da mostrare.
struct PreviewOrderTransport: OrderSubmissionTransport {
    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        throw .unavailable(outcomeMayHaveCommitted: false)
    }
}

extension OrderDelivery {
    static var preview: OrderDelivery {
        OrderDelivery(outbox: PreviewOrderOutbox(), transport: PreviewOrderTransport())
    }
}
#endif
