import Foundation
import Network

/// Finta stampante Epson: un server HTTP minimo che risponde ciò che gli si dice
/// e conserva l'ultimo corpo ricevuto. Prova il driver senza hardware.
final class FakeEpsonServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "fake-epson")
    private let lock = NSLock()
    private var _lastBody = ""
    private let responseXML: String

    var lastBody: String { lock.lock(); defer { lock.unlock() }; return _lastBody }
    var port: UInt16 { listener.port?.rawValue ?? 0 }

    init(responding responseXML: String) throws {
        self.responseXML = responseXML
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params, on: .any)
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.start(queue: queue)
        // Attenzione: con `.on(.any)` la porta NON è nil prima del bind, è
        // Optional(0). Aspettare che sia non-nil uscirebbe subito con porta 0 e
        // i test finirebbero per connettersi al nulla: si attende rawValue != 0.
        var waited = 0
        while (listener.port?.rawValue ?? 0) == 0 && waited < 300 {
            usleep(10_000); waited += 1
        }
    }

    func stop() { listener.cancel() }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveRequest(conn, accumulated: Data())
    }

    /// Una POST non arriva per forza in un pezzo solo: le intestazioni possono
    /// stare in un segmento TCP e il corpo nel successivo. Si continua a leggere
    /// finché non si è ricevuto tutto il corpo dichiarato da Content-Length,
    /// altrimenti si registra un corpo vuoto e il test non vede ciò che è stato
    /// davvero inviato.
    private func receiveRequest(_ conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, _ in
            guard let self else { return }
            var buffer = accumulated
            if let data { buffer.append(data) }

            guard let request = String(data: buffer, encoding: .utf8),
                  let headerEnd = request.range(of: "\r\n\r\n")
            else {
                if isComplete { self.respond(on: conn, body: "") }
                else { self.receiveRequest(conn, accumulated: buffer) }
                return
            }

            let body = String(request[headerEnd.upperBound...])
            let expected = Self.contentLength(in: String(request[..<headerEnd.lowerBound]))
            if !isComplete, body.utf8.count < expected {
                self.receiveRequest(conn, accumulated: buffer)
                return
            }
            self.respond(on: conn, body: body)
        }
    }

    private func respond(on conn: NWConnection, body: String) {
        lock.lock(); _lastBody = body; lock.unlock()
        let response = "HTTP/1.1 200 OK\r\n"
            + "Content-Type: text/xml\r\n"
            + "Content-Length: \(responseXML.utf8.count)\r\n"
            + "Connection: close\r\n\r\n"
            + responseXML
        conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private static func contentLength(in headers: String) -> Int {
        for line in headers.split(separator: "\r\n") where
            line.lowercased().hasPrefix("content-length:") {
            return Int(line.dropFirst("content-length:".count)
                .trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }
}
