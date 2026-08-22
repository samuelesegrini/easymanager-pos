public import Foundation
public import Observation
public import EMCore
public import EMHardwareKit
public import EMFiscalIT
public import EMMoney

/// Il modello del conto alla cassa: carica righe e pagamenti, incassa (contanti o
/// elettronico, con o senza terminale), e al saldo batte UN documento fiscale,
/// timbrandone il numero, e il conto si chiude.
///
/// Un solo scontrino per ordine in v1: i pagamenti (anche split/misti) diventano
/// le righe pagamento del documento battuto al saldo. Il POS reale si usa quando
/// `terminal` è presente; altrimenti l'esito elettronico si registra a mano.
@MainActor
@Observable
public final class CheckoutModel {
    public internal(set) var bill = Bill(lines: [], covers: 0, coverChargeCents: 0, discountCents: 0)
    public internal(set) var payments: [Payment] = []
    public internal(set) var lastFailure: CheckoutFailure?
    public internal(set) var lastFiscalEmission: FiscalEmissionResult?
    /// Resto calcolato sull'ultimo pagamento in contanti sopra residuo.
    public internal(set) var lastChangeDue: Money = .zero
    /// La mancia registrata su questo conto.
    ///
    /// Vive qui e **non** dentro ``CheckoutSession``, di proposito: la sessione è
    /// ciò da cui si costruisce il documento commerciale, e una mancia lì dentro
    /// prima o poi finirebbe in un totale fiscale. Non è un corrispettivo, non
    /// genera IVA e non abbassa il residuo — il conto va pagato tutto lo stesso.
    public internal(set) var tip: Money = .zero
    /// Stato canonico del flow di checkout.
    ///
    /// Usalo invece di derivare stato UI o recovery da `payments`, `outstanding`,
    /// `lastFailure` e `lastFiscalEmission` separatamente.
    public internal(set) var phase: CheckoutPhase = .idle
    /// Audit trail limitato degli eventi di dominio del checkout.
    ///
    /// Il log conserva gli eventi più recenti ed è tagliato secondo
    /// ``CheckoutConfiguration/maximumEventLogCount``.
    public internal(set) var eventLog: [CheckoutEvent] = []
    /// Note operative locali aggiunte dal cassiere durante il checkout.
    public internal(set) var operatorNotes: [CheckoutOperatorNote] = []
    /// Stato di lock operativo visto dalla sessione corrente.
    public internal(set) var sessionLockStatus: CheckoutSessionLockStatus = .unlocked
    /// Comandi locali da sincronizzare quando la persistenza torna disponibile.
    public internal(set) var offlineCommands: [CheckoutOfflineCommand] = []
    /// I documenti fiscali già registrati per questo ordine.
    ///
    /// Si leggono in ``load()`` insieme al resto: sono loro a dire se il conto è
    /// già stato battuto, anche quando il modello viene ricostruito da zero e non
    /// ricorda ``lastFiscalEmission``. Ed è da qui che il saldo di un sospeso
    /// prende gli estremi del documento da richiamare.
    public internal(set) var fiscalDocuments: [FiscalDocument] = []

    var fiscalEmissionInProgress: FiscalDocumentKind?
    /// L'operazione di cassa che sta muovendo denaro in questo momento, se c'è.
    ///
    /// Ogni incasso quota l'importo contro il residuo **prima** di attendere rete
    /// o POS. Senza questo lock due incassi lanciati insieme leggono lo stesso
    /// residuo e lo registrano entrambi: il conto va in negativo e non si chiude
    /// più, perché il documento fiscale non pareggia.
    var operationInProgress: CheckoutOperation?

    /// Testo pronto per la UI, derivato dallo stato tipizzato.
    public var lastError: String? { lastFailure?.displayMessage }

    /// Policy di produzione usata da questa sessione di checkout.
    public var checkoutConfiguration: CheckoutConfiguration { configuration }

    /// Il cliente loyalty agganciato al conto: i pagamenti lo portano con sé, così
    /// i punti maturano sul database senza che la cassa debba ricordarsene.
    public internal(set) var customer: CustomerPoints?
    /// Le regole punti configurate, per sapere quanto vale un punto in sconto.
    public internal(set) var loyaltySettings: LoyaltySettings = .standard
    /// `true` quando questo conto è già stato lasciato in sospeso.
    ///
    /// Cambia cosa esce dalla RT al saldo: non un secondo scontrino di vendita,
    /// ma un documento di **saldo** che richiama quello battuto il giorno del
    /// pasto con l'importo non riscosso. Per una prestazione di servizi quel
    /// secondo documento è dovuto — il momento impositivo IVA è il pagamento
    /// (circolare AdE 3/E del 21/02/2020).
    public internal(set) var isSuspended = false

    let orderId: UUID
    let staffId: UUID?
    let orders: any CheckoutOrderDataStore
    let checkout: any CheckoutPaymentDataStore
    let loyalty: any CheckoutLoyaltyDataStore
    let fiscal: any FiscalDevice
    let terminal: (any PaymentDevice)?
    let configuration: CheckoutConfiguration

    /// Costruisce il modello di un conto. Nulla viene letto qui: le righe, i
    /// pagamenti e le regole punti arrivano con ``load()``, da chiamare in `.task`.
    /// - Parameters:
    ///   - client: Il client verso il database.
    ///   - orderId: L'ordine da incassare.
    ///   - staffId: Chi sta alla cassa; timbrato su ogni pagamento e documento.
    ///   - fiscal: Il registratore telematico che batte i documenti.
    ///   - terminal: Il terminale di pagamento (POS), o `nil` per POS manuale —
    ///     l'esito elettronico si registra a mano.
    ///   - configuration: Le regole operative della postazione: scenario, profilo
    ///     fiscale, metodi di pagamento abilitati e conferme richieste.
    public convenience init(
        client: SupabaseClient,
        orderId: UUID,
        staffId: UUID?,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?,
        configuration: CheckoutConfiguration = .standard
    ) {
        self.init(
            orderId: orderId,
            staffId: staffId,
            orders: OrderRepository(client: client),
            checkout: CheckoutRepository(client: client),
            loyalty: LoyaltyRepository(client: client),
            fiscal: fiscal,
            terminal: terminal,
            configuration: configuration
        )
    }

    /// Costruisce un modello di checkout da dipendenze data-store esplicite.
    ///
    /// Usa questo inizializzatore quando l'app host richiede persistenza custom,
    /// repository offline-first, test deterministici o un adapter che avvolge
    /// Supabase con logging, retry o comportamento specifico del tenant.
    public init(
        orderId: UUID,
        staffId: UUID?,
        orders: any CheckoutOrderDataStore,
        checkout: any CheckoutPaymentDataStore,
        loyalty: any CheckoutLoyaltyDataStore,
        fiscal: any FiscalDevice,
        terminal: (any PaymentDevice)?,
        configuration: CheckoutConfiguration = .standard
    ) {
        self.orderId = orderId
        self.staffId = staffId
        self.orders = orders
        self.checkout = checkout
        self.loyalty = loyalty
        self.fiscal = fiscal
        self.terminal = terminal
        self.configuration = configuration
    }

    #if PreviewSupport
    /// Costruisce un modello da fixture immutabili, così le preview possono
    /// renderizzare sezioni che normalmente dipendono da repository Supabase e
    /// hardware.
    init(
        preview fixture: CheckoutPreviewFixture,
        customer: CustomerPoints? = nil,
        isSuspended: Bool = false,
        failure: CheckoutFailure? = nil
    ) {
        let client = SupabaseConfig.makeClient()
        self.orderId = UUID(uuidString: "00000000-0000-0000-0000-00000000CA55") ?? UUID()
        self.staffId = nil
        self.orders = OrderRepository(client: client)
        self.checkout = CheckoutRepository(client: client)
        self.loyalty = LoyaltyRepository(client: client)
        // I doppi del pacchetto, non quelli del kit hardware: i mock di
        // `EMHardwareKit` sono usciti dal target principale e vivono nel
        // prodotto `EMHardwareKitTesting`, che una preview non deve linkare.
        self.fiscal = MockCheckoutFiscalDevice()
        self.terminal = MockCheckoutPaymentDevice()
        self.configuration = .standard
        self.bill = fixture.bill
        self.payments = fixture.payments
        self.customer = customer
        self.isSuspended = isSuspended
        self.lastFailure = failure
        if let failure {
            self.phase = .failed(failure)
        } else {
            self.phase = checkoutPhase(for: self.session)
        }
    }
    #endif

}
