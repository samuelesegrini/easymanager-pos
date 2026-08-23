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
    ///
    /// **Si deriva dal conto**, tranne quando qualcosa è in corso: caricamento,
    /// emissione sulla RT, o l'errore dell'ultima operazione. Era una proprietà
    /// che ogni operazione riuscita doveva ricordarsi di riscrivere, e `recordTip`
    /// non lo faceva — una mancia dopo un errore lasciava la cassa in `.failed`
    /// per sempre.
    public var phase: CheckoutPhase {
        transientPhase ?? checkoutPhase(for: session, lastFiscalEmission: lastFiscalEmission)
    }

    /// La fase di ciò che sta succedendo adesso, se sta succedendo qualcosa.
    ///
    /// Si azzera all'inizio di ogni operazione: è ciò che rende impossibile
    /// dimenticarsene, perché nessuna operazione comincia senza annunciarsi.
    var transientPhase: CheckoutPhase? = .idle
    /// L'ultima fase annunciata nel log, per non ripetere `phaseChanged`.
    var announcedPhase: CheckoutPhase = .idle
    /// Audit trail limitato degli eventi di dominio del checkout.
    ///
    /// Il log conserva gli eventi più recenti ed è tagliato secondo
    /// ``CheckoutConfiguration/maximumEventLogCount``.
    public internal(set) var eventLog: [CheckoutEvent] = []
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
    /// Lo store delle rettifiche, se lo store lo dichiara. Risolto una volta
    /// alla composizione invece che a ogni operazione.
    let adjustments: (any CheckoutCashierAdjustmentDataStore)?
    /// Lo store degli annulli, se lo store lo dichiara.
    let reversals: (any CheckoutPaymentReversalDataStore)?
    let fiscal: any FiscalDevice
    let terminal: (any PaymentDevice)?
    let configuration: CheckoutConfiguration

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
        self.adjustments = checkout.resolvedAdjustments
        self.reversals = checkout.resolvedReversals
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
        let store = CheckoutPreviewStore()
        self.orderId = UUID(uuidString: "00000000-0000-0000-0000-00000000CA55") ?? UUID()
        self.staffId = nil
        self.orders = store
        self.checkout = store
        self.loyalty = store
        self.adjustments = store.resolvedAdjustments
        self.reversals = store.resolvedReversals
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
        // Le preview partono da uno stato già deciso: la fase transitoria è
        // l'errore da disegnare, oppure niente e la fase segue il conto.
        self.transientPhase = failure.map { .failed($0) }
        self.announcedPhase = self.phase
    }
    #endif

}
