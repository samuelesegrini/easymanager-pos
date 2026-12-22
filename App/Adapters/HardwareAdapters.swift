import EMCheckout
import EMCheckoutFiscalIT
import EMCoreDomain
import EMFiscalIT
import EMHardwareKit

// Dalla 0.1 l'hub non consegna piu' i dispositivi: espone le operazioni, e la
// cassa le riceve attraverso le sue due porte (`CheckoutFiscalIssuing`,
// `CheckoutPaymentAuthorizing`). Qui l'app decide quali porte aprire.

/// Le porte hardware della cassa, ricavate da un hub.
struct CheckoutHardware: Sendable {
    /// Il registratore fiscale, se configurato: senza non si batte.
    var fiscal: (any CheckoutFiscalIssuing)?
    /// I terminali di pagamento configurati: senza, il POS si registra a mano.
    var terminals: [any CheckoutPaymentAuthorizing]
    /// Apre il cassetto dei contanti, se la postazione sa chi lo comanda.
    var cassetto: (@Sendable () async throws -> Void)?

    static let none = CheckoutHardware(fiscal: nil, terminals: [], cassetto: nil)

    static func from(_ composizione: HardwareComposer.Result) async -> CheckoutHardware {
        let hub = composizione.hub
        var terminals: [any CheckoutPaymentAuthorizing] = composizione.terminali.map {
            HardwareCheckoutPaymentAuthorizer(hub: hub, deviceID: $0.id, displayName: $0.nome)
        }
        // Satispay non legge carte: accanto resta il POS che la cassa non vede.
        if !terminals.isEmpty, composizione.terminali.allSatisfy({ $0.driver == "satispay" }) {
            terminals.insert(CartaAMano(), at: 0)
        }
        return CheckoutHardware(
            fiscal: await hub.hasDevice(role: .fiscal) ? HardwareCheckoutFiscalIssuer(hub: hub) : nil,
            terminals: terminals,
            cassetto: await cassetto(hub)
        )
    }

    static func cassetto(_ hub: HardwareHub) async -> (@Sendable () async throws -> Void)? {
        await hub.hasCashDrawer ? { @Sendable in try await hub.openCashDrawer() } : nil
    }

    /// Le regole della cassa con questi dispositivi.
    ///
    /// Un conto pagato si chiude sempre, anche con la RT ferma o assente: il
    /// tavolo si libera e la vendita resta fra quelle da regolarizzare.
    var configurazione: CheckoutConfiguration {
        CheckoutConfiguration(hasFiscalDevice: fiscal != nil, allowsClosingWithoutReceipt: true)
    }
}

/// Il registratore di un locale che non ne ha uno configurato: non stampa, e lo dice.
struct RegistratoreAssente: CheckoutFiscalIssuing {
    func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        throw CheckoutFiscalNotPrinted(message: String(
            localized: "Nessun registratore fiscale configurato in Hardware."))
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
