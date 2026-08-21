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
        requiresFiscalActionConfirmation: Bool = true,
        maximumEventLogCount: Int = 100
    ) {
        self.scenario = scenario
        self.fiscalProfile = fiscalProfile
        self.paymentPolicy = paymentPolicy
        self.orchestrationPolicy = orchestrationPolicy ?? .standard(for: scenario)
        self.maximumVoucherCount = max(1, maximumVoucherCount)
        self.requiresFiscalActionConfirmation = requiresFiscalActionConfirmation
        self.maximumEventLogCount = max(1, maximumEventLogCount)
    }

    public static let standard = CheckoutConfiguration()
}
