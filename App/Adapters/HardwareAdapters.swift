import EMCheckout
import EMCheckoutFiscalIT
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit

// Dalla 0.1 l'hub non consegna piu' i dispositivi: espone le operazioni, e la
// cassa le riceve attraverso le sue due porte (`CheckoutFiscalIssuing`,
// `CheckoutPaymentAuthorizing`). Qui l'app decide quali porte aprire.

extension HardwareHub {
    /// Se nell'hub c'e' un dispositivo per quel ruolo, che risponda o no.
    ///
    /// Una RT spenta resta una RT configurata: la cassa deve provarci e dire
    /// perche' non va, non fingere che il registratore non esista.
    func hasDevice(role: HardwareRole) async -> Bool {
        await diagnosticSnapshot(refreshing: false).entries.contains { $0.role == role }
    }

    /// Cosa sanno fare i dispositivi registrati con un ruolo: una RT che non
    /// stampa il rapporto X non deve offrire il pulsante.
    func capabilities(role: HardwareRole) async -> Set<HardwareCapability> {
        await diagnosticSnapshot(refreshing: false).entries
            .filter { $0.role == role }
            .reduce(into: []) { $0.formUnion($1.capabilities) }
    }
}

/// Le porte hardware della cassa, ricavate da un hub.
struct CheckoutHardware: Sendable {
    /// Il registratore fiscale, se configurato: senza non si batte.
    var fiscal: (any CheckoutFiscalIssuing)?
    /// Il terminale di pagamento, se configurato: senza il POS si registra a mano.
    var terminal: (any CheckoutPaymentAuthorizing)?

    static let none = CheckoutHardware(fiscal: nil, terminal: nil)

    static func from(_ hub: HardwareHub) async -> CheckoutHardware {
        CheckoutHardware(
            fiscal: await hub.hasDevice(role: .fiscal) ? HardwareCheckoutFiscalIssuer(hub: hub) : nil,
            terminal: await hub.hasDevice(role: .payment) ? HardwareCheckoutPaymentAuthorizer(hub: hub) : nil
        )
    }
}

extension EMCoreDomain.TransmissionStatus {
    /// L'esito che la RT dichiara, nel vocabolario del registro documenti.
    init(_ transmission: FiscalTransmission) {
        switch transmission {
        case .ok: self = .ok
        case .errore: self = .errore
        case .sconosciuto: self = .sconosciuto
        }
    }
}
