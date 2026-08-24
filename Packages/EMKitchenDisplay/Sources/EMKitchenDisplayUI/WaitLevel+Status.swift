public import EMKitchenDisplay
public import EMDesignSystem

extension WaitLevel: VocabolarioDiStato {}

public extension WaitLevel {
    /// L'escalation dell'attesa nel vocabolario comune: in tempo, in accumulo,
    /// in ritardo. Prima era un `Color` scelto qui; adesso è un significato, e il
    /// colore lo decide la tavolozza — la stessa che usa il magazzino per le
    /// scadenze, che è lo stesso semaforo.
    var status: EMStatus {
        switch self {
        case .calmo: EMStatus(role: .quiete, symbol: "checkmark",
                              label: String(localized: "In tempo", bundle: .module))
        case .attesa: EMStatus(role: .attesa, symbol: "clock",
                               label: String(localized: "In attesa", bundle: .module))
        case .ritardo: EMStatus(role: .urgenza, symbol: "exclamationmark",
                                label: String(localized: "In ritardo", bundle: .module))
        }
    }
}
