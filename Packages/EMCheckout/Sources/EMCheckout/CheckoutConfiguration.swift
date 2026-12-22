/// Policy di produzione per una sessione di checkout.
///
/// Tieni qui le regole specifiche dell'installazione invece di incorporarle
/// nella vista o nel modello. Il default conserva il comportamento originale
/// del ristorante italiano.
public struct CheckoutConfiguration: Sendable, Equatable {
    /// Contesto operativo della cassa.
    public let scenario: CheckoutScenario
    /// Mappatura fra reparti fiscali e aliquote IVA usata per costruire i documenti RT.
    public let fiscalProfile: FiscalProfile
    /// Regole operative per registrare pagamenti.
    public let paymentPolicy: CheckoutPaymentPolicy
    /// Regole dinamiche per raccomandazioni, preferenza di chiusura e recuperi sicuri.
    public let orchestrationPolicy: CheckoutOrchestrationPolicy
    /// Numero massimo di buoni pasto inseribili dal cassiere nella UI standard.
    public let maximumVoucherCount: Int
    /// Mostra in cassa le sezioni di diagnostica: stato del lock, note operative,
    /// coda dei comandi offline e registro degli eventi.
    ///
    /// Spente per default, e non per pudore. Un registratore di cassa che mostra
    /// al cassiere la propria coda di sincronizzazione e il proprio audit trail
    /// gli sta chiedendo di leggere quattro sezioni che non gli servono per
    /// incassare, in mezzo a quelle che gli servono. Restano raggiungibili quando
    /// una postazione fa da banco di assistenza, o quando si sta cercando un
    /// guasto — che sono i due momenti in cui valgono davvero.
    ///
    /// I dati non spariscono: ``CheckoutModel/eventLog`` resta leggibile.
    /// Cambia solo chi lo ha davanti agli occhi durante un servizio.
    public let showsOperatorDiagnostics: Bool

    /// Percentuale massima di sconto che il cassiere può applicare da solo.
    ///
    /// **Non è un'autorizzazione.** È un limite locale, che il modello applica
    /// prima di chiamare il database: serve a rendere difficile l'errore di
    /// battitura e a costringere i casi grossi a passare da chi ha la chiave del
    /// gestionale. Chi ha accesso al database, o a un client scritto a mano, non
    /// lo incontra nemmeno. Un'autorizzazione vera richiede identità e permessi
    /// verificati sul server, che oggi non ci sono (il PIN non autorizza niente).
    ///
    /// `100` lascia scontare fino ad azzerare il conto; `0` disabilita lo sconto.
    public let maximumDiscountPercentage: Int
    /// `false` quando la postazione non ha un registratore telematico: si incassa
    /// e si chiude «da regolarizzare», ma non si batte.
    public let hasFiscalDevice: Bool
    /// Permette di chiudere un conto pagato quando la RT non stampa.
    ///
    /// La vendita resta segnata come ``FiscalDocumentKind/emergenza``: chi la
    /// abilita si impegna a trasmetterla con la procedura di emergenza.
    public let allowsClosingWithoutReceipt: Bool
    /// Richiede conferma del cassiere prima di emettere un documento fiscale.
    public let requiresFiscalActionConfirmation: Bool
    /// Numero massimo di eventi di dominio conservati da ``CheckoutModel/eventLog``.
    ///
    /// Tienilo limitato in produzione, così un checkout lasciato aperto per un
    /// turno lungo non aumenta l'uso di memoria dopo molte azioni del cassiere.
    public let maximumEventLogCount: Int

    public init(
        scenario: CheckoutScenario = .restaurant,
        fiscalProfile: FiscalProfile = .italianRestaurant,
        paymentPolicy: CheckoutPaymentPolicy = .standard,
        orchestrationPolicy: CheckoutOrchestrationPolicy? = nil,
        maximumVoucherCount: Int = 20,
        maximumDiscountPercentage: Int = 20,
        showsOperatorDiagnostics: Bool = false,
        requiresFiscalActionConfirmation: Bool = true,
        maximumEventLogCount: Int = 100,
        hasFiscalDevice: Bool = true,
        allowsClosingWithoutReceipt: Bool = false
    ) {
        self.hasFiscalDevice = hasFiscalDevice
        self.allowsClosingWithoutReceipt = allowsClosingWithoutReceipt
        self.scenario = scenario
        self.fiscalProfile = fiscalProfile
        self.paymentPolicy = paymentPolicy
        self.orchestrationPolicy = orchestrationPolicy ?? .standard
        self.maximumVoucherCount = max(1, maximumVoucherCount)
        self.maximumDiscountPercentage = min(100, max(0, maximumDiscountPercentage))
        self.showsOperatorDiagnostics = showsOperatorDiagnostics
        self.requiresFiscalActionConfirmation = requiresFiscalActionConfirmation
        self.maximumEventLogCount = max(1, maximumEventLogCount)
    }

    public static let standard = CheckoutConfiguration()
}
