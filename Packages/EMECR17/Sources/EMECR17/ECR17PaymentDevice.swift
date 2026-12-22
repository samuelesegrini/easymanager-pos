import Dispatch
public import EMHardwareKit
public import EMMoney
import Foundation

/// Un POS che parla il Protocollo 17, lo scambio fra cassa e terminale diffuso
/// fra i gestori italiani, sulla rete del locale.
///
/// La cassa manda l'importo, il cliente paga, il terminale risponde: nessuno
/// ridigita la cifra. Ogni operazione apre una connessione sua.
///
/// - Important: scritto da fonti pubbliche e provato contro un terminale
///   simulato, **non** contro un POS vero.
public struct ECR17PaymentDevice: PaymentInquiryDevice {
    /// Come si raggiunge il terminale e come gli si parla.
    public let configuration: ECR17Configuration
    private let queue = DispatchQueue(label: "EMECR17", qos: .userInitiated, attributes: .concurrent)
    private let now: @Sendable () -> Date

    /// Crea il driver di un terminale.
    public init(configuration: ECR17Configuration) {
        self.init(configuration: configuration, now: { Date() })
    }

    init(configuration: ECR17Configuration, now: @escaping @Sendable () -> Date) {
        self.configuration = configuration
        self.now = now
    }

    /// Identificativo derivato dall'indirizzo e dal codice terminale.
    public var id: HardwareDeviceID {
        HardwareDeviceID("ecr17-\(configuration.host)-\(configuration.terminalID)")
    }

    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: configuration.host) }

    /// Incassa, e sa dire com'è finita l'ultima operazione.
    public var capabilities: Set<HardwareCapability> { [.electronicPayment, .paymentInquiry] }

    /// Manda l'importo al terminale e aspetta che il cliente paghi.
    ///
    /// - Throws: Un `HardwareIssue` solo se il terminale non può aver ricevuto
    ///   l'importo. Se è partito e la risposta manca o non si legge, l'esito è
    ///   ``EMHardwareKit/PaymentOutcome/uncertain(reason:)``.
    public func pay(_ amount: Money) async throws -> PaymentOutcome {
        let request = try ECR17Request.payment(amount, configuration: configuration)
        do {
            return try await exchange(
                request, timeout: configuration.paymentTimeout
            ) { $0.isPaymentResult }.paymentOutcome
        } catch let failure as ECR17Failure {
            guard failure.provesNotExecuted else {
                return .uncertain(reason: failure == .noReply ? "nessuna risposta dal POS" : "risposta non leggibile")
            }
            throw issue(for: failure)
        }
    }

    /// Chiede al terminale di ripetere l'ultimo esito.
    ///
    /// Il protocollo non ripete l'**importo**: chi chiama deve riconoscere
    /// l'operazione dall'ora e dal riferimento.
    public func lastPayment() async throws -> PaymentRecord? {
        let request = try ECR17Request.lastResult(configuration)
        do {
            let message = try await exchange(
                request, timeout: configuration.inquiryTimeout
            ) { $0.isPaymentResult }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            let outcome = message.paymentOutcome
            let completedAt = message.completedAt(now: now(), calendar: calendar)
            return PaymentRecord(
                outcome: outcome,
                completedAt: completedAt,
                summary: summary(of: outcome, reference: message.reference, completedAt: completedAt)
            )
        } catch let failure as ECR17Failure {
            throw issue(for: failure)
        }
    }

    /// Interroga il terminale senza muovere denaro.
    public func status() async -> HardwareStatus {
        do {
            let request = try ECR17Request.status(configuration)
            _ = try await exchange(request, timeout: configuration.inquiryTimeout) { $0.code == "s" }
            return .ready
        } catch let failure as ECR17Failure {
            return .unavailable(issue(for: failure))
        } catch let issue as HardwareIssue {
            return .unavailable(issue)
        } catch {
            return .unavailable(.unknown(String(describing: error)))
        }
    }

    /// Una domanda su una connessione nuova, fuori dal pool cooperativo.
    ///
    /// Non si interrompe se il task che la chiede viene cancellato: il cliente
    /// sta già avvicinando la carta, e smettere di ascoltare non lo ferma.
    private func exchange(
        _ payload: [UInt8],
        timeout: TimeInterval,
        expecting matches: @escaping @Sendable (ECR17Message) -> Bool
    ) async throws -> ECR17Message {
        let configuration = configuration
        let endpoint = HardwareEndpoint(hostAndPort: configuration.host)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result {
                    let link: ECR17Socket
                    do {
                        link = try ECR17Socket(
                            host: endpoint.host,
                            port: endpoint.port ?? ECR17Configuration.defaultPort,
                            timeout: .seconds(configuration.connectionTimeout)
                        )
                    } catch {
                        throw ECR17Failure.notSent
                    }
                    return try ECR17Session(
                        link: link,
                        mode: configuration.lrcMode,
                        timeout: .seconds(timeout),
                        limit: .seconds(timeout * 4)
                    ).exchange(payload, expecting: matches)
                })
            }
        }
    }

    private func issue(for failure: ECR17Failure) -> HardwareIssue {
        switch failure {
        case .notSent, .noReply:
            .notReachable(endpoint: configuration.host)
        case .refused:
            .rejected(code: "ecr17-nak",
                      message: "il POS non riconosce i messaggi: controlla codice terminale e controllo LRC")
        case .unreadable:
            .malformedResponse("controllo LRC diverso da quello configurato")
        }
    }

    private func summary(
        of outcome: PaymentOutcome, reference: String, completedAt: Date?
    ) -> String {
        let result = switch outcome {
        case .approved: reference.isEmpty ? "approvata" : reference
        case .declined(let reason), .uncertain(let reason): reason
        case .cancelled: "annullata"
        }
        guard let completedAt else { return result }
        return "\(result), \(completedAt.formatted(date: .numeric, time: .shortened))"
    }
}
