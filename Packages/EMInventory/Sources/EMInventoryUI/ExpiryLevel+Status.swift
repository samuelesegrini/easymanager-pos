public import EMInventory
public import EMDesignSystem

extension ExpiryLevel: VocabolarioDiStato {}

public extension ExpiryLevel {
    /// Il semaforo delle scadenze nel vocabolario comune.
    var status: EMStatus {
        switch self {
        case .ok: EMStatus(role: .quiete, symbol: "checkmark",
                           label: String(localized: "In tempo", bundle: .module))
        case .vicina: EMStatus(role: .attesa, symbol: "clock.badge.exclamationmark",
                               label: String(localized: "In scadenza", bundle: .module))
        case .scaduta: EMStatus(role: .urgenza, symbol: "xmark.octagon",
                                label: String(localized: "Scaduto", bundle: .module))
        }
    }
}
