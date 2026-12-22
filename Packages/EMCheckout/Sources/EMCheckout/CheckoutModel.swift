public import Foundation
public import Observation
public import EMMoney
public import EMLoyalty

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
    /// Un pagamento con carta di cui non si sa ancora l'esito.
    ///
    /// Finché c'è, il conto è fermo: si verifica con
    /// ``verifyPendingTerminalPayment()`` o si chiude con
    /// ``resolvePendingTerminalPayment(_:)``.
    public internal(set) var pendingTerminalPayment: CheckoutTerminalAttempt?
    /// Che cosa ha risposto il terminale all'ultima verifica, se non è bastato.
    public internal(set) var terminalFinding: CheckoutTerminalFinding?
    /// I terminali fra cui scegliere, nell'ordine in cui sono stati dati.
    ///
    /// Si riempie in ``load()``. Vuoto quando la carta si registra a mano.
    public internal(set) var terminalChoices: [CheckoutTerminalChoice] = []
    /// Il terminale che riceverà il prossimo importo: il primo, finché il
    /// cassiere non ne sceglie un altro con ``selectTerminal(id:)``.
    public internal(set) var selectedTerminalID: String?
    /// Il codice lotteria, il codice fiscale o la partita IVA da stampare.
    public internal(set) var receiptCustomer: CheckoutReceiptCustomer?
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

    /// Una stampa è rimasta senza risposta: lo scontrino può essere uscito.
    public internal(set) var fiscalOutcomeUnknown = false

    var fiscalEmissionInProgress: FiscalDocumentKind?
    /// L'operazione di cassa che sta muovendo denaro in questo momento, se c'è.
    ///
    /// Ogni incasso quota l'importo contro il residuo **prima** di attendere rete
    /// o POS. Senza questo lock due incassi lanciati insieme leggono lo stesso
    /// residuo e lo registrano entrambi: il conto va in negativo e non si chiude
    /// più, perché il documento fiscale non pareggia.
    var operationInProgress: CheckoutOperation?

    /// Policy di produzione usata da questa sessione di checkout.
    public var checkoutConfiguration: CheckoutConfiguration { configuration }

    /// Il cliente loyalty agganciato al conto: i pagamenti lo portano con sé, così
    /// l'adapter loyalty possa attribuire correttamente l'operazione.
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
    /// Lo store dei tentativi sul POS, se lo store lo dichiara. Senza, un esito
    /// incerto vive solo in questo modello.
    let attempts: (any CheckoutTerminalAttemptDataStore)?
    let fiscal: any CheckoutFiscalIssuing
    let terminals: [any CheckoutPaymentAuthorizing]
    let configuration: CheckoutConfiguration

    /// Costruisce un modello di checkout da dipendenze data-store esplicite.
    ///
    /// Usa questo inizializzatore quando l'app host richiede persistenza custom,
    /// repository offline-first, test deterministici o un adapter che avvolge
    /// un backend remoto con logging, retry o comportamento specifico.
    public init(
        orderId: UUID,
        staffId: UUID?,
        orders: any CheckoutOrderDataStore,
        checkout: any CheckoutPaymentDataStore,
        loyalty: any CheckoutLoyaltyDataStore,
        fiscal: any CheckoutFiscalIssuing,
        terminals: [any CheckoutPaymentAuthorizing],
        configuration: CheckoutConfiguration = .standard
    ) {
        self.orderId = orderId
        self.staffId = staffId
        self.orders = orders
        self.checkout = checkout
        self.loyalty = loyalty
        self.adjustments = checkout.resolvedAdjustments
        self.reversals = checkout.resolvedReversals
        self.attempts = checkout.resolvedTerminalAttempts
        self.fiscal = fiscal
        self.terminals = terminals
        self.configuration = configuration
    }

    /// Costruisce un modello di checkout con un terminale solo, o nessuno.
    public convenience init(
        orderId: UUID,
        staffId: UUID?,
        orders: any CheckoutOrderDataStore,
        checkout: any CheckoutPaymentDataStore,
        loyalty: any CheckoutLoyaltyDataStore,
        fiscal: any CheckoutFiscalIssuing,
        terminal: (any CheckoutPaymentAuthorizing)?,
        configuration: CheckoutConfiguration = .standard
    ) {
        self.init(
            orderId: orderId, staffId: staffId, orders: orders, checkout: checkout,
            loyalty: loyalty, fiscal: fiscal, terminals: terminal.map { [$0] } ?? [],
            configuration: configuration
        )
    }
}
