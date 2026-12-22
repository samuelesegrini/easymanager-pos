import Dispatch
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Una connessione TCP bloccante con le scadenze, per i driver che parlano a byte.
///
/// I socket e non `Network`: la conversazione è una sequenza di domande e
/// risposte, e scritta in fila si legge. Va usata con ``run(_:)``, che la tiene
/// su una coda sua e mai sul pool cooperativo.
package final class DeviceSocket {
    package struct Failure: Error {}

    private static let queue = DispatchQueue(
        label: "EMHardwareKit.socket", qos: .userInitiated, attributes: .concurrent
    )

    /// Esegue una conversazione bloccante fuori dal pool cooperativo.
    ///
    /// Non si interrompe se il task che la chiede viene cancellato: smettere di
    /// ascoltare non ferma un dispositivo che ha già ricevuto il comando.
    package static func run<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try body() }) }
        }
    }

    private let descriptor: Int32

    /// Apre la connessione, o lancia entro `timeout`.
    package init(host: String, port: Int, timeout: Duration) throws {
        guard (1...65535).contains(port) else { throw Failure() }
        var hints = unsafe addrinfo()
        unsafe hints.ai_family = AF_UNSPEC
        #if canImport(Darwin)
        unsafe hints.ai_socktype = SOCK_STREAM
        #else
        unsafe hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        var list: UnsafeMutablePointer<addrinfo>?
        guard unsafe getaddrinfo(host, String(port), &hints, &list) == 0 else { throw Failure() }
        defer { unsafe freeaddrinfo(list) }

        let deadline = ContinuousClock.now + timeout
        var candidate = unsafe list
        while let address = unsafe candidate {
            if let connected = unsafe Self.connect(address.pointee, until: deadline) {
                descriptor = connected
                return
            }
            unsafe candidate = address.pointee.ai_next
        }
        throw Failure()
    }

    deinit { _ = close(descriptor) }

    /// Manda tutti i byte. Se lancia, almeno l'ultimo non è partito.
    package func send(_ bytes: [UInt8]) throws {
        let deadline = ContinuousClock.now + .seconds(5)
        var sent = 0
        while sent < bytes.count {
            let count = bytes.withUnsafeBytes { buffer in
                #if canImport(Darwin)
                unsafe Darwin.send(descriptor, buffer.baseAddress! + sent, buffer.count - sent, 0)
                #else
                unsafe Glibc.send(descriptor, buffer.baseAddress! + sent, buffer.count - sent, Int32(MSG_NOSIGNAL))
                #endif
            }
            if count > 0 {
                sent += count
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN || errno == EWOULDBLOCK {
                guard Self.wait(descriptor, for: Int16(POLLOUT), until: deadline) else { throw Failure() }
            } else {
                throw Failure()
            }
        }
    }

    /// Aspetta dei byte fino a `deadline`: `nil` se il tempo è scaduto, un array
    /// vuoto se dall'altra parte hanno chiuso.
    package func receive(until deadline: ContinuousClock.Instant) throws -> [UInt8]? {
        while true {
            guard Self.wait(descriptor, for: Int16(POLLIN), until: deadline) else { return nil }
            var buffer = [UInt8](repeating: 0, count: 2048)
            let count = buffer.withUnsafeMutableBytes { bytes in
                unsafe recv(descriptor, bytes.baseAddress!, bytes.count, 0)
            }
            if count >= 0 { return Array(buffer.prefix(count)) }
            guard errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK else { throw Failure() }
        }
    }

    private static func connect(_ address: addrinfo, until deadline: ContinuousClock.Instant) -> Int32? {
        let descriptor = unsafe socket(address.ai_family, address.ai_socktype, address.ai_protocol)
        guard descriptor >= 0 else { return nil }
        #if canImport(Darwin)
        // Scrivere su una connessione chiusa ucciderebbe l'app con un segnale.
        var on: Int32 = 1
        _ = unsafe setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        // Senza, un terminale spento terrebbe fermi per più di un minuto.
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        #if canImport(Darwin)
        let result = unsafe Darwin.connect(descriptor, address.ai_addr, address.ai_addrlen)
        #else
        let result = unsafe Glibc.connect(descriptor, address.ai_addr, address.ai_addrlen)
        #endif
        if result == 0 { return descriptor }
        if errno == EINPROGRESS, wait(descriptor, for: Int16(POLLOUT), until: deadline) {
            var error: Int32 = 0
            var size = socklen_t(MemoryLayout<Int32>.size)
            if unsafe getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &error, &size) == 0, error == 0 {
                return descriptor
            }
        }
        _ = close(descriptor)
        return nil
    }

    private static func wait(_ descriptor: Int32, for events: Int16, until deadline: ContinuousClock.Instant) -> Bool {
        while true {
            let remaining = ContinuousClock.now.duration(to: deadline)
            guard remaining > .zero else { return false }
            let milliseconds = remaining.components.seconds * 1000
                + remaining.components.attoseconds / 1_000_000_000_000_000 + 1
            var request = pollfd(fd: descriptor, events: events, revents: 0)
            let ready = unsafe poll(&request, 1, Int32(clamping: milliseconds))
            // Un errore sulla connessione lo riporta la chiamata che segue.
            if ready > 0 { return true }
            if ready < 0, errno != EINTR { return true }
        }
    }
}
