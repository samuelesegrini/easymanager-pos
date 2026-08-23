import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMIntegrationsKit

// Le conversioni dei vocabolari che nascono in pacchetti senza design system.
//
// `EMCore`, `EMHardwareKit` ed `EMIntegrationsKit` non conoscono EMDesignSystem
// e non devono iniziare adesso: EMCore e' il livello dei dati, e la stessa
// ragione per cui non ha un catalogo di stringhe vale per i colori. L'app e' il
// compositore, quindi la traduzione sta qui.

// Qui `String(localized:)` non porta `bundle:`: siamo nel target app, e il
// bundle principale e' quello giusto.
extension EMStatus {
    /// L'esito dell'invio all'Agenzia delle Entrate.
    init(transmission: TransmissionStatus) {
        switch transmission {
        case .ok:
            self.init(role: .quiete, symbol: "checkmark.icloud",
                      label: String(localized: "Inviato"))
        case .errore:
            self.init(role: .urgenza, symbol: "exclamationmark.icloud",
                      label: String(localized: "Invio fallito"))
        case .sconosciuto:
            self.init(role: .neutro, symbol: "questionmark.circle",
                      label: String(localized: "Esito sconosciuto"))
        }
    }

    /// L'esito che la RT **dichiara** di aver avuto sull'ultimo invio.
    ///
    /// Distinto da ``init(transmission:)``: quello e' l'esito registrato nel
    /// registro documenti (`EMCore`), questo e' cio' che il dispositivo risponde
    /// adesso (`EMHardwareKit`). I casi coincidono, i tipi no — e tenerli
    /// separati e' cio' che impedisce di scambiare «cosa dice la RT» con «cosa
    /// abbiamo scritto».
    init(fiscal: FiscalTransmission) {
        switch fiscal {
        case .ok: self.init(transmission: .ok)
        case .errore: self.init(transmission: .errore)
        case .sconosciuto: self.init(transmission: .sconosciuto)
        }
    }

    /// Il ciclo di vita di un conto.
    init(order: OrderStatus) {
        switch order {
        case .aperto:
            self.init(role: .corso, symbol: "fork.knife",
                      label: String(localized: "Aperto"))
        case .chiuso:
            self.init(role: .neutro, symbol: "checkmark.circle",
                      label: String(localized: "Chiuso"))
        case .annullato:
            self.init(role: .neutro, symbol: "xmark.circle",
                      label: String(localized: "Annullato"))
        }
    }

    /// Se un dispositivo risponde, e come.
    ///
    /// Prendeva un `DeviceHealth`, che aveva due soli casi — ok e guasto — ed
    /// era un vocabolario parallelo a `HardwareStatus`. Due strade per la stessa
    /// domanda rispondevano cose diverse: una interrogava il dispositivo,
    /// l'altra tornava sempre «pronto». Ne è rimasta una, e ha tre casi, perché
    /// **degradato** è uno stato vero: una stampante col coperchio aperto ha
    /// risposto, e dire «non risponde» sarebbe una diagnosi sbagliata che manda
    /// a controllare la rete invece del coperchio.
    init(device: HardwareStatus) {
        switch device {
        case .ready:
            self.init(role: .quiete, symbol: "checkmark.circle",
                      label: String(localized: "Pronto"))
        case .degraded(let issue):
            self.init(role: .richiamo, symbol: "exclamationmark.circle",
                      label: issue.displayMessage)
        case .unavailable(let issue):
            // Il messaggio del driver e' l'unica cosa che dice *cosa* non va:
            // buttarlo lascerebbe l'operatore davanti a un triangolo rosso muto.
            self.init(role: .urgenza, symbol: "exclamationmark.triangle",
                      label: issue.displayMessage)
        }
    }

    /// Lo stato di un ordine arrivato da un portale esterno.
    init(external: ExternalOrderState) {
        switch external {
        case .accepted:
            self.init(role: .corso, symbol: "checkmark",
                      label: String(localized: "Accettato"))
        case .rejected:
            self.init(role: .urgenza, symbol: "xmark",
                      label: String(localized: "Rifiutato"))
        case .ready:
            self.init(role: .richiamo, symbol: "bag.badge.checkmark",
                      label: String(localized: "Pronto per il ritiro"))
        }
    }
}


// Le conformanze dei quattro vocabolari che l'app traduce. Stanno qui per la
// stessa ragione delle conversioni: i tipi nascono in pacchetti che il design
// system non lo conoscono, e l'app e' il compositore.
extension TransmissionStatus: @retroactive VocabolarioDiStato {
    public var status: EMStatus { EMStatus(transmission: self) }
}

extension OrderStatus: @retroactive VocabolarioDiStato {
    public var status: EMStatus { EMStatus(order: self) }
}

extension ExternalOrderState: @retroactive VocabolarioDiStato {
    public var status: EMStatus { EMStatus(external: self) }
}

extension FiscalTransmission: @retroactive VocabolarioDiStato {
    public var status: EMStatus { EMStatus(fiscal: self) }
}
