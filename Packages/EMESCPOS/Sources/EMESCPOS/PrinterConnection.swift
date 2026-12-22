public import EMHardwareKit
import Foundation

/// Il filo che porta i byte a una stampante: la rete, o quello che ci mette l'app.
///
/// Il kit ha solo la rete, ``TCPPrinterConnection``. Il Bluetooth LE sta fuori
/// perché vuole un permesso, e il permesso lo chiede l'app.
public protocol PrinterConnection: Sendable {
    /// Che cosa distingue questa stampante dalle altre: l'indirizzo, o il nome.
    var identifier: String { get }
    /// L'indirizzo di rete, se ne ha uno.
    var endpoint: HardwareEndpoint? { get }

    /// Manda i byte e raccoglie la risposta.
    ///
    /// - Parameters:
    ///   - bytes: I byte da mandare, tutti.
    ///   - replyLength: Quanti byte aspettare; zero per non aspettare.
    ///   - timeout: Quanto aspettarli.
    /// - Returns: I byte arrivati in tempo: meno del previsto, anche nessuno, se
    ///   la stampante non risponde. Molte non lo fanno, e non è un errore.
    /// - Throws: `HardwareIssue.notReachable(endpoint:)` se i byte non sono
    ///   partiti tutti.
    func send(_ bytes: [UInt8], replyLength: Int, timeout: Duration) async throws -> [UInt8]
}

/// Una stampante sulla rete del locale, di solito alla porta 9100.
public struct TCPPrinterConnection: PrinterConnection {
    /// La porta quando l'indirizzo non la dice.
    public static let defaultPort = 9100

    private let host: String
    private let connectionTimeout: Duration

    /// Crea il collegamento.
    /// - Parameters:
    ///   - host: L'indirizzo come `"ip"` oppure `"ip:porta"`.
    ///   - connectionTimeout: Quanto aspettare che la stampante accetti.
    public init(host: String, connectionTimeout: Duration = .seconds(5)) {
        self.host = host
        self.connectionTimeout = connectionTimeout
    }

    /// L'indirizzo configurato.
    public var identifier: String { host }
    /// L'indirizzo, nella forma che la diagnostica sa mostrare.
    public var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: host) }

    /// Apre una connessione, manda i byte, legge la risposta e chiude.
    public func send(_ bytes: [UInt8], replyLength: Int, timeout: Duration) async throws -> [UInt8] {
        let host = host
        let connectionTimeout = connectionTimeout
        return try await DeviceSocket.run {
            let endpoint = HardwareEndpoint(hostAndPort: host)
            let socket: DeviceSocket
            do {
                socket = try DeviceSocket(
                    host: endpoint.host, port: endpoint.port ?? Self.defaultPort, timeout: connectionTimeout
                )
                try socket.send(bytes)
            } catch {
                throw HardwareIssue.notReachable(endpoint: host)
            }
            let deadline = ContinuousClock.now + timeout
            var reply: [UInt8] = []
            while reply.count < replyLength,
                  let received = try? socket.receive(until: deadline), !received.isEmpty {
                reply += received
            }
            return reply
        }
    }
}
