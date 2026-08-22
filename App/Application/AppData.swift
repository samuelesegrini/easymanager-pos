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
    // Moduli di dominio usati dalle schermate di amministrazione dell'app.
    let menu: MenuCatalog
    let tables: Tables
    let devices: Devices
    let workforce: Workforce
    let orders: Orders
    let register: CheckoutLedger
    let integrations: Integrations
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
        register = client.checkout
        integrations = client.integrations
        recipes = client.inventory
        checkout = CheckoutComposition(
            bills: EMCoreCheckoutOrderData(orders: client.orders),
            payments: EMCoreCheckoutPaymentData(checkout: client.checkout),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: client.loyalty)
        )
        orderTaking = OrderTakingComposition(
            catalog: EMCoreOrderCatalogData(menu: client.menu, devices: client.devices),
            session: EMCoreOrderSessionData(orders: client.orders, menu: client.menu)
        )
        floorPlan = client.tables
        kitchen = client.kitchen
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
extension EMCoreConfiguration {
    /// Configurazione deliberatamente irraggiungibile.
    ///
    /// Le preview delle schermate di amministrazione mostrano così lo stato di
    /// errore vero invece di dati inventati che in produzione non esistono.
    static let preview = EMCoreConfiguration(
        endpoint: URL(string: "https://preview.easymanager.invalid")!,
        publicKey: "preview",
        sessionPersistence: .memory
    )
}

/// Sessione di postazione per preview e test: risponde senza rete.
struct PreviewStationSession: AppSession {
    var station: Station = .previewCassa

    func restore() async throws -> Station { station }
    func configure(_ credentials: StationCredentials) async throws -> Station { station }
    func verifyPIN(staffID: UUID, pin: String) async throws -> Bool { true }
    func updateFeedback(soundEnabled: Bool, hapticsEnabled: Bool, volume: Int) async throws {}
}

extension AppData {
    static var preview: AppData {
        do {
            return try .live(configuration: .preview)
        } catch {
            preconditionFailure("La configurazione di preview deve essere valida: \(error)")
        }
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
