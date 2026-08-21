/// Contesto operativo per un flusso di checkout.
///
/// Usa uno scenario per modellare il comportamento del package intorno al flusso
/// reale servito. I ristoranti possono lasciare conti in sospeso per un saldo
/// successivo, mentre quick service e retail richiedono normalmente una chiusura
/// immediata.
public enum CheckoutScenario: Sendable, Equatable, CaseIterable {
    /// Flusso da ristorante con conto cliente, coperti, sospesi e saldo successivo.
    case restaurant

    /// Flusso da banco ottimizzato per pagamento immediato e alta rotazione.
    case quickService

    /// Flusso da negozio o commerciante, in cui ogni vendita si chiude subito.
    case retail

    /// Il nome dello scenario come lo legge un operatore.
    ///
    /// Serve perché lo scenario finisce dentro frasi mostrate in cassa. Senza,
    /// l'interpolazione stampa il nome del `case` — «non disponibili per
    /// restaurant» — che è una parola inglese in mezzo a una frase italiana.
    public var displayName: String {
        switch self {
        case .restaurant:
            String(localized: "ristorante", bundle: .module)
        case .quickService:
            String(localized: "banco veloce", bundle: .module)
        case .retail:
            String(localized: "negozio", bundle: .module)
        }
    }

    /// Indica se lo scenario può parcheggiare un conto non pagato per un saldo futuro.
    public var supportsSuspendedBills: Bool {
        switch self {
        case .restaurant:
            true
        case .quickService, .retail:
            false
        }
    }

    /// Indica se lo scenario supporta naturalmente il coperto.
    public var supportsCoverCharge: Bool {
        switch self {
        case .restaurant:
            true
        case .quickService, .retail:
            false
        }
    }

}
