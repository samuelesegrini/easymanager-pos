import EMCheckout
import EMCoreDomain
import EMHardwareKit
import EMMoney
import Foundation
import Observation

/// Quello che la cassa mostra mentre un servizio in rete aspetta il cliente.
///
/// Il POS sul banco mostra l'importo da sé. Qui il lettore può essere dall'altra
/// parte della sala, e per Satispay lo schermo dell'iPad **è** il lettore.
@Observable
@MainActor
final class AttesaPagamento {
    struct Richiesta: Identifiable, Equatable {
        let id = UUID()
        let nome: String
        let importo: Money
        /// Il testo del QR, per i servizi che non hanno un lettore.
        let qr: String?
    }

    var richiesta: Richiesta?
    /// Il cassiere ha chiesto di fermarsi. Il servizio può ancora dire di no.
    private(set) var annullata = false

    func comincia(_ richiesta: Richiesta) {
        annullata = false
        self.richiesta = richiesta
    }

    func annulla() { annullata = true }
    func finisci() { richiesta = nil }
}

/// Un POS che sta dietro un servizio in rete: SumUp, Stripe o Satispay.
///
/// L'importo non parte da qui: il server manda quello del tentativo che la cassa
/// ha appena scritto per questo dispositivo. Poi si chiede com'è andata finché
/// non si sa.
struct PagamentoOnline: PaymentInquiryDevice {
    let dispositivo: UUID
    let nome: String
    let servizio: any PagamentiOnlineData
    /// Assente dove nessuno incassa: diagnostica e amministrazione.
    var attesa: AttesaPagamento?
    var intervallo: Duration = .milliseconds(1_500)
    /// Dopo quanto si smette di aspettare il cliente e si annulla.
    var pazienza: Duration = .seconds(180)
    /// Dopo l'annullo, quanto si aspetta di sapere com'è finita.
    var pazienzaFinale: Duration = .seconds(20)

    /// Come lo scrive la migrazione `00051`: il server cerca il tentativo così.
    static func identificativo(_ dispositivo: UUID) -> HardwareDeviceID {
        HardwareDeviceID("online:\(dispositivo.uuidString.lowercased())")
    }

    var id: HardwareDeviceID { Self.identificativo(dispositivo) }
    var endpoint: HardwareEndpoint? { nil }
    var capabilities: Set<HardwareCapability> { [.electronicPayment, .paymentInquiry] }

    func pay(_ amount: Money) async throws -> PaymentOutcome {
        let avviato: OnlinePayment
        do {
            avviato = try await servizio.avvia(dispositivo: dispositivo)
        } catch {
            guard error.mutationDisposition == .mayHaveCommitted else {
                throw HardwareIssue.rejected(code: "online", message: error.displayMessage)
            }
            return .uncertain(reason: error.displayMessage)
        }
        if avviato.state == .nonInviato {
            throw HardwareIssue.rejected(code: "online", message: avviato.detail ?? nome)
        }
        if let esito = Self.esito(avviato) { return esito }
        guard avviato.state == .inCorso else { return .uncertain(reason: avviato.detail ?? nome) }

        await attesa?.comincia(.init(nome: nome, importo: amount, qr: avviato.qrText))
        let esito = await aspetta()
        await attesa?.finisci()
        return esito
    }

    private func aspetta() async -> PaymentOutcome {
        let orologio = ContinuousClock()
        var scadenza = orologio.now + pazienza
        var annullato = false
        while true {
            if !annullato, await attesa?.annullata == true || orologio.now >= scadenza {
                annullato = true
                scadenza = orologio.now + pazienzaFinale
                if let ultimo = try? await servizio.annulla(dispositivo: dispositivo),
                   let esito = Self.esito(ultimo) { return esito }
            }
            // Una lettura caduta non dice niente del pagamento: si richiede.
            if let ultimo = try? await servizio.ultimo(dispositivo: dispositivo),
               let esito = Self.esito(ultimo) { return esito }
            if annullato, orologio.now >= scadenza {
                return .uncertain(reason: String(localized: "\(nome) non dice com'è finita."))
            }
            try? await Task.sleep(for: intervallo)
        }
    }

    func lastPayment() async throws -> PaymentRecord? {
        guard let ultimo = try await servizio.ultimo(dispositivo: dispositivo) else { return nil }
        let esito = Self.esito(ultimo) ?? .uncertain(reason: ultimo.detail ?? nome)
        return PaymentRecord(outcome: esito, completedAt: ultimo.startedAt, summary: Self.riassunto(ultimo, nome: nome))
    }

    func status() async -> HardwareStatus {
        do {
            guard let problema = try await servizio.problema(dispositivo: dispositivo) else { return .ready }
            return .unavailable(.unknown(problema.isEmpty ? nome : problema))
        } catch {
            return .unavailable(.unknown(error.displayMessage))
        }
    }

    /// `nil` finché non si sa.
    static func esito(_ pagamento: OnlinePayment) -> PaymentOutcome? {
        switch pagamento.state {
        case .approvato: .approved(reference: pagamento.reference ?? "")
        case .negato: .declined(reason: pagamento.detail ?? String(localized: "Pagamento rifiutato"))
        case .annullato: .cancelled
        // Il server lo scrive solo quando il servizio non ha ricevuto l'importo.
        case .nonInviato: .declined(reason: pagamento.detail ?? String(localized: "Pagamento non inviato"))
        case .inCorso, .incerto: nil
        }
    }

    private static func riassunto(_ pagamento: OnlinePayment, nome: String) -> String {
        let stato = switch pagamento.state {
        case .approvato: String(localized: "approvato")
        case .negato: String(localized: "rifiutato")
        case .annullato: String(localized: "annullato")
        case .nonInviato: String(localized: "non inviato")
        case .inCorso, .incerto: String(localized: "in attesa")
        }
        return [nome, stato, pagamento.reference ?? pagamento.detail].compactMap(\.self).joined(separator: " · ")
    }
}

/// La carta passata su un POS che la cassa non comanda.
///
/// Serve quando in Hardware c'è solo Satispay: senza questa voce ogni carta
/// finirebbe a chiedere un QR, e il POS sul banco non si potrebbe più segnare.
struct CartaAMano: CheckoutPaymentAuthorizing {
    /// Uno per schermata: due casse che segnano una carta non si aspettano.
    let terminalID = "a-mano:\(UUID().uuidString.lowercased())"
    var displayName: String { String(localized: "Carta, segnata a mano") }

    func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        .approved(reference: "")
    }
}
