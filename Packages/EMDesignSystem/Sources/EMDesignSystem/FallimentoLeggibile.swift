// Packages/EMDesignSystem/Sources/EMDesignSystem/FallimentoLeggibile.swift

/// Un fallimento che conosce le parole con cui si mostra.
///
/// Esiste perché il percorso che porta un errore sullo schermo era una
/// convenzione e non un'interfaccia. Chi scriveva `error.localizedDescription`
/// compilava: `Error` lo offre sempre, e su un `enum` che non conforma
/// `LocalizedError` restituisce il ponte NSError — «The operation couldn't be
/// completed. (EasyManager.AdminDataFailure error 0.)». In inglese, davanti a
/// chi gestisce il locale, in un'app che parla italiano.
///
/// L'errore 0 era il caso peggiore: l'esito incerto, l'unico in cui riprovare
/// può stampare il documento due volte. Si leggeva come un rifiuto qualunque.
///
/// I fallimenti che attraversano questa seam la conformano; quelli che non
/// devono arrivarci — ``EMCoreError`` e il vocabolario della persistenza — no,
/// ed è la conformità mancante a dirlo.
public protocol FallimentoLeggibile: Error {
    /// La frase che legge chi sta lavorando. Mai un nome di tipo Swift, mai un
    /// codice, mai l'inglese.
    var displayMessage: String { get }
}

extension EMNoticeState {
    /// L'avviso di un fallimento che sa dirsi.
    ///
    /// È la ragione per cui il protocollo esiste: da qui in poi mostrare un
    /// errore significa passarlo, non stringificarlo.
    public init(
        _ kind: EMNoticeKind = .errore,
        _ failure: some FallimentoLeggibile,
        azione: EMNoticeAction? = nil
    ) {
        self.init(kind, failure.displayMessage, azione: azione)
    }
}

/// Come è andata a finire una scrittura che non è andata a finire bene.
///
/// Ogni pacchetto traduce ``EMCoreError`` in un proprio fallimento — è la seam,
/// e serve a non far entrare il vocabolario della persistenza dove non deve
/// stare. Ma gli otto casi sono gli stessi ovunque, e con loro le otto frasi:
/// scritte sette volte, divergevano sette volte.
///
/// Il tipo resta di chi lo espone. Le parole stanno qui.
public enum EsitoDiPersistenza: Sendable, Equatable {
    case annullata
    /// La scrittura può essere passata: è l'unico caso in cui riprovare fa il
    /// danno due volte, e va detto per intero.
    case esitoIncerto
    case serverNonRaggiungibile
    case sessioneScaduta
    case nonTrovato(String)
    case rifiutata(String)
    case rispostaNonValida
    case nonRiuscita

    public var displayMessage: String {
        switch self {
        case .annullata:
            String(localized: "Operazione annullata.", bundle: .module)
        case .esitoIncerto:
            String(localized: "Esito incerto: verifica prima di riprovare.", bundle: .module)
        case .serverNonRaggiungibile:
            String(localized: "Server non raggiungibile.", bundle: .module)
        case .sessioneScaduta:
            String(localized: "Sessione scaduta: accedi di nuovo.", bundle: .module)
        case .nonTrovato(let cosa):
            String(localized: "Non trovato: \(cosa).", bundle: .module)
        case .rifiutata(let codice):
            String(localized: "Operazione rifiutata (\(codice)).", bundle: .module)
        case .rispostaNonValida:
            String(localized: "Risposta del server non valida.", bundle: .module)
        case .nonRiuscita:
            String(localized: "Operazione non riuscita.", bundle: .module)
        }
    }
}

extension Error {
    /// La frase da mostrare quando il tipo dell'errore non è noto staticamente.
    ///
    /// I `catch` non tipizzati restano dove un servizio compone più fallimenti
    /// diversi. Lì `localizedDescription` compila e mente: su un `enum` che non
    /// conforma `LocalizedError` restituisce il ponte NSError, in inglese, con
    /// dentro il nome del tipo Swift.
    ///
    /// Questo chiede all'errore se sa dirsi, e quando non lo sa dice una cosa
    /// vera invece di una cosa illeggibile. Chi ha un tipo noto non passa di
    /// qui: usa ``FallimentoLeggibile/displayMessage`` direttamente.
    public var messaggioPerOperatore: String {
        if let leggibile = self as? any FallimentoLeggibile { return leggibile.displayMessage }
        return String(localized: "Operazione non riuscita.", bundle: .module)
    }
}
