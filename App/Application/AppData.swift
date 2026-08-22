import Foundation
import EMCheckout
import EMCore
import EMFiscalIT
import EMFloorPlanManager
import EMHardwareKit
import EMInventoryManager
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
protocol AppSession: Sendable {
    func restore() async throws -> Station
    func configure(_ credentials: StationCredentials) async throws -> Station
    func verifyPIN(staffID: UUID, pin: String) async throws -> Bool
    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws
}

extension StationSession: AppSession {}

/// Le tre superfici di persistenza che EMCheckout pretende insieme.
///
/// Viaggiano sempre in trio — un conto senza i suoi incassi non è un conto — e
/// ogni schermata che incassa dovrebbe altrimenti ripetere lo stesso
/// costruttore a otto argomenti.
struct CheckoutComposition: Sendable {
    let bills: any CheckoutOrderDataStore
    let payments: any CheckoutCashierAdjustmentDataStore
    let loyalty: any CheckoutLoyaltyDataStore

    @MainActor
    func model(
        orderID: UUID,
        staffID: UUID?,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?
    ) -> CheckoutModel {
        CheckoutModel(
            orderId: orderID,
            staffId: staffID,
            orders: bills,
            checkout: payments,
            loyalty: loyalty,
            fiscal: fiscal,
            terminal: terminal
        )
    }
}

/// Le due letture che la presa comanda pretende insieme: cosa si può ordinare e
/// su quale ordine lo si sta scrivendo.
struct OrderTakingComposition: Sendable {
    let catalog: any OrderCatalogData
    let session: any OrderSessionData
}

/// Le dipendenze strette che l'app consegna alla presentazione.
///
/// È l'unico posto del target applicazione che vede un ``EMCoreClient``: da qui
/// in poi ogni schermata riceve il singolo modulo di dominio — o l'interfaccia
/// del pacchetto — che usa davvero. Una vista che tiene l'intero client non si
/// può disegnare in una preview né guidare da un test.
struct AppData: Sendable {
    // Moduli di dominio EMCore, per le schermate che l'app possiede da sé:
    // menù, sale, hardware, personale, incasso, documenti fiscali, integrazioni
    // e la ricetta di un piatto. Non hanno un pacchetto proprio, quindi non
    // hanno nemmeno un'interfaccia propria da possedere.
    let menu: MenuCatalog
    let tables: Tables
    let devices: Devices
    let workforce: Workforce
    let orders: Orders
    let fiscalLedger: CheckoutLedger
    let integrations: Integrations
    /// Il magazzino visto dalla scheda del piatto: prodotti, costi, ricetta.
    ///
    /// Convive con ``inventory`` senza duplicarlo: la ricetta è una schermata
    /// dell'app, dentro la scheda del piatto; il magazzino è di
    /// `EMInventoryManager`, che possiede la propria interfaccia. Stesso modulo
    /// EMCore sotto, due proprietari sopra.
    let recipes: Inventory

    // Interfacce possedute dai pacchetti, già adattate su EMCore.
    let checkout: CheckoutComposition
    let orderTaking: OrderTakingComposition
    let floorPlan: any FloorPlanData
    let kitchen: any KitchenData
    let inventory: any InventoryData
    let loyalty: any LoyaltyData
    let reservations: any ReservationsData

    /// Costruisce le dipendenze da un client vivo. Resta interno al target:
    /// il client non attraversa questa funzione.
    init(client: EMCoreClient) {
        menu = client.menu
        tables = client.tables
        devices = client.devices
        workforce = client.workforce
        orders = client.orders
        fiscalLedger = client.checkout
        integrations = client.integrations
        recipes = client.inventory
        checkout = CheckoutComposition(
            bills: EMCoreCheckoutOrderData(orders: client.orders),
            payments: EMCoreCheckoutPaymentData(checkout: client.checkout),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: client.loyalty)
        )
        orderTaking = OrderTakingComposition(
            catalog: EMCoreOrderCatalogData(menu: client.menu),
            session: EMCoreOrderSessionData(orders: client.orders, menu: client.menu)
        )
        floorPlan = EMCoreFloorPlanData(tables: client.tables)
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
            transport: orders
        )
    }
}

#if DEBUG
/// Sessione di postazione per preview e test: risponde senza rete.
struct PreviewStationSession: AppSession {
    var station: Station = .previewCassa

    func restore() async throws -> Station { station }
    func configure(_ credentials: StationCredentials) async throws -> Station { station }
    func verifyPIN(staffID: UUID, pin: String) async throws -> Bool { true }
    func updateFeedback(soundEnabled: Bool, hapticsEnabled: Bool, volume: Int) async throws {}
}

extension AppData {
    /// Dipendenze deterministiche: nessuna configurazione, nessuna connessione.
    ///
    /// Le schermate mostrano lo stato «dati non disponibili», che è quello vero
    /// quando il backend non c'è — non dati inventati che in produzione non
    /// esistono.
    static var preview: AppData { AppData(client: .unavailable) }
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
