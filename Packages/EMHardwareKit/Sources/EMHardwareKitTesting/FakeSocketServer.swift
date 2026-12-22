import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Un dispositivo finto in ascolto su un socket vero, per provare i driver che
/// parlano a byte senza avere l'apparecchio.
///
/// A ogni blocco ricevuto chiama `respond` con tutto quello che è arrivato su
/// quella connessione e manda indietro i byte restituiti.
package final class FakeSocketServer: @unchecked Sendable {
    package let port: Int
    private let listener: Int32
    private let lock = NSLock()
    private var bytes: [UInt8] = []

    /// Tutti i byte ricevuti, su tutte le connessioni.
    package var received: [UInt8] { lock.withLock { bytes } }

    package init(respond: @escaping @Sendable (_ received: [UInt8]) -> [UInt8]) {
        #if canImport(Darwin)
        let stream = SOCK_STREAM
        #else
        let stream = Int32(SOCK_STREAM.rawValue)
        #endif
        let listener = socket(AF_INET, stream, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        unsafe address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = unsafe bind(listener, $0, size)
                _ = unsafe getsockname(listener, $0, &size)
            }
        }
        _ = listen(listener, 8)
        self.listener = listener
        port = Int(UInt16(bigEndian: address.sin_port))
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(listener, nil, nil)
                guard client >= 0 else { return }
                self?.serve(client, respond)
            }
        }
    }

    deinit {
        // `shutdown` sveglia chi sta aspettando in `accept`, `close` da sola no.
        _ = shutdown(listener, Int32(SHUT_RDWR))
        _ = close(listener)
    }

    private func serve(_ client: Int32, _ respond: ([UInt8]) -> [UInt8]) {
        defer { _ = close(client) }
        var conversation: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = buffer.withUnsafeMutableBytes { unsafe read(client, $0.baseAddress, $0.count) }
            guard count > 0 else { return }
            conversation += buffer.prefix(count)
            lock.withLock { bytes += buffer.prefix(count) }
            let reply = respond(conversation)
            guard !reply.isEmpty else { continue }
            _ = reply.withUnsafeBytes { unsafe write(client, $0.baseAddress, $0.count) }
        }
    }
}
