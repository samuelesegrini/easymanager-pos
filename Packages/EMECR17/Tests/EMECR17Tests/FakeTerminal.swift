import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import EMECR17

/// Un POS finto in ascolto su un socket vero: riceve, conserva quello che gli
/// arriva e segue un copione.
final class FakeTerminal: @unchecked Sendable {
    enum Step {
        /// Aspetta un messaggio della cassa.
        case expect
        case send([UInt8])
        case pause(milliseconds: UInt32)
        case close
    }

    let port: Int
    private let listener: Int32
    private let lock = NSLock()
    private var frames: [[UInt8]] = []

    /// I messaggi applicativi ricevuti, senza buste.
    var received: [String] {
        lock.withLock { frames.map { String(decoding: $0, as: UTF8.self) } }
    }

    init(_ script: [Step]) {
        #if canImport(Darwin)
        let stream = SOCK_STREAM
        #else
        let stream = Int32(SOCK_STREAM.rawValue)
        #endif
        let listener = socket(AF_INET, stream, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(listener, $0, size)
                _ = getsockname(listener, $0, &size)
            }
        }
        _ = listen(listener, 4)
        self.listener = listener
        port = Int(UInt16(bigEndian: address.sin_port))
        Thread.detachNewThread { [self] in run(script) }
    }

    private func run(_ script: [Step]) {
        let client = accept(listener, nil, nil)
        defer { _ = close(client); _ = close(listener) }
        for step in script {
            switch step {
            case .expect:
                guard let frame = readFrame(client) else { return }
                lock.withLock { frames.append(frame) }
            case .send(let bytes):
                _ = bytes.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
            case .pause(let milliseconds):
                usleep(milliseconds * 1000)
            case .close:
                return
            }
        }
        // Tiene aperta la connessione finché la cassa non la chiude.
        while readByte(client) != nil {}
    }

    private func readByte(_ client: Int32) -> UInt8? {
        var byte: UInt8 = 0
        return read(client, &byte, 1) == 1 ? byte : nil
    }

    private func readFrame(_ client: Int32) -> [UInt8]? {
        while let first = readByte(client) {
            guard first == ECR17Codec.stx else { continue }
            var payload: [UInt8] = []
            while let byte = readByte(client), byte != ECR17Codec.etx { payload.append(byte) }
            return readByte(client) == nil ? nil : payload
        }
        return nil
    }
}

/// Le risposte di un terminale, nelle posizioni del protocollo.
enum Reply {
    static let ack = ECR17Codec(mode: .standard).control(ECR17Codec.ack)
    static let nak = ECR17Codec(mode: .standard).control(ECR17Codec.nak)
    static let progress: [UInt8] = [ECR17Codec.soh] + Array("INSERIRE CARTA      ".utf8) + [ECR17Codec.eot]

    static func frame(_ text: String, mode: ECR17LRCMode = .standard) -> [UInt8] {
        ECR17Codec(mode: mode).frame(Array(text.utf8))
    }

    static func approved(day: String = "0011230", mode: ECR17LRCMode = .standard) -> [UInt8] {
        frame("12345678" + "0" + "E" + "00" + "************1234567" + "CLI" + "654321" + day
              + "1" + "00000000001" + "001234" + "000099", mode: mode)
    }

    static func declined(_ text: String) -> [UInt8] {
        frame("12345678" + "0" + "E" + "01" + text.padding(toLength: 24, withPad: " ", startingAt: 0))
    }
}
