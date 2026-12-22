import EMHardwareKit
import EMHardwareKitTesting
import Foundation
import Synchronization
import Testing
@testable import EMESCPOS

/// Una stampante finta: conserva quello che riceve e risponde secondo copione.
private final class FakePrinter: PrinterConnection {
    let identifier = "finta"
    let endpoint: HardwareEndpoint? = nil
    private let state: Mutex<(received: [[UInt8]], replies: [[UInt8]])>

    init(replies: [[UInt8]] = []) { state = Mutex(([], replies)) }

    var received: [[UInt8]] { state.withLock { $0.received } }

    func send(_ bytes: [UInt8], replyLength: Int, timeout: Duration) async throws -> [UInt8] {
        state.withLock {
            $0.received.append(bytes)
            return replyLength == 0 || $0.replies.isEmpty ? [] : $0.replies.removeFirst()
        }
    }
}

@Suite("Stampanti ESC/POS e Star")
struct ReceiptPrinterTests {
    private let ready: [UInt8] = [0x12, 0x12]

    /// Le righe stampate, senza i comandi in testa.
    private func rows(_ document: PrintDocument, _ profile: ReceiptPrinterProfile = .init()) -> String {
        String(decoding: ReceiptEncoder(profile: profile).document(document), as: UTF8.self)
    }

    @Test("Una comanda ESC/POS: azzeramento, titolo grande, righe e taglio")
    func escPOSDocument() {
        let bytes = ReceiptEncoder(profile: .init()).document(PrintDocument(
            title: "CUCINA", lines: [.init(text: "Pizza", quantity: 2), .init(text: "cotta", indented: true)]
        ))
        let expected: [UInt8] = [0x1B, 0x40, 0x1C, 0x2E, 0x1B, 0x74, 19]
            + [0x1D, 0x21, 0x11] + Array("CUCINA\n".utf8) + [0x1D, 0x21, 0x00, 0x0A]
            + [0x1D, 0x21, 0x00] + Array("2 x Pizza\n".utf8) + [0x1D, 0x21, 0x00]
            + [0x1D, 0x21, 0x00] + Array("  cotta\n".utf8) + [0x1D, 0x21, 0x00]
            + [0x0A, 0x0A, 0x0A, 0x1D, 0x56, 0x42, 0x00]
        #expect(bytes == expected)
    }

    @Test("Star usa i suoi comandi")
    func starDocument() {
        let bytes = ReceiptEncoder(profile: .init(language: .star))
            .document(PrintDocument(title: "BAR", lines: []))
        #expect(bytes == [0x1B, 0x40, 0x1B, 0x1D, 0x74, 4, 0x1B, 0x57, 1, 0x1B, 0x68, 1]
            + Array("BAR\n".utf8) + [0x1B, 0x57, 0, 0x1B, 0x68, 0, 0x0A, 0x0A, 0x0A, 0x0A, 0x1B, 0x64, 0x03])
    }

    @Test("Accenti ed euro: tabella 858, oppure ASCII")
    func characters() {
        let document = PrintDocument(title: "", lines: [.init(text: "Caffè 2 € – ’ñ漢")], cutAtEnd: false)
        let accented = ReceiptEncoder(profile: .init()).document(document)
        #expect(accented.contains(0x8A) && accented.contains(0xD5) && accented.contains(0xA4))
        #expect(rows(document, .init(characters: .ascii)).contains("Caffe' 2 EUR - 'n?"))
    }

    @Test("Un accento scomposto è lo stesso accento")
    func decomposedAccent() {
        let document = PrintDocument(title: "", lines: [.init(text: "caffe\u{300}")])
        #expect(ReceiptEncoder(profile: .init()).document(document).contains(0x8A))
    }

    @Test("Va a capo fra le parole, con il rientro, e spezza quelle troppo lunghe")
    func wrapping() {
        let profile = ReceiptPrinterProfile(columns: 16)
        let document = PrintDocument(title: "", lines: [
            .init(text: "senza cipolla e senza aglio", indented: true),
            .init(text: "supercalifragilistico"),
        ])
        let text = rows(document, profile)
        #expect(text.contains("  senza cipolla\n  e senza aglio\n"))
        #expect(text.contains("supercalifragili\nstico\n"))
    }

    @Test("Una nota non può comandare la stampante")
    func controlCharacters() {
        let bytes = ReceiptEncoder(profile: .init())
            .document(PrintDocument(title: "", lines: [.init(text: "a\u{1B}p\u{10}b")], cutAtEnd: false))
        #expect(bytes.filter { $0 == 0x1B }.count == 2)
        #expect(!bytes.contains(0x10))
    }

    @Test("Senza carta non si stampa, e lo si dice", arguments: [
        ([0x12, 0x72] as [UInt8], HardwareIssue.paperOut), ([0x32, 0x12], .paperOut), ([0x16, 0x12], .coverOpen),
    ])
    func refusesWhenNotReady(reply: [UInt8], issue: HardwareIssue) async {
        let printer = FakePrinter(replies: [reply])
        await #expect(throws: issue) {
            try await ReceiptPrinter(connection: printer).print(PrintDocument(title: "X", lines: []))
        }
        #expect(printer.received.count == 1)
    }

    @Test("Star: coperchio, carta e pronta")
    func starStatus() async {
        func status(_ reply: [UInt8]) -> ReceiptPrinterStatus { .init(reply: reply, language: .star) }
        #expect(status([0x23, 0x06, 0, 0, 0, 0, 0]) == .ready)
        #expect(status([0x23, 0x06, 0x28, 0, 0, 0, 0]) == .coverOpen)
        #expect(status([0x23, 0x06, 0x08, 0, 0, 0x08, 0]) == .paperOut)
        #expect(status([0x23]) == .silent)
    }

    @Test("Una stampante che non parla mai stampa lo stesso")
    func silentPrinter() async throws {
        let printer = FakePrinter()
        try await ReceiptPrinter(connection: printer).print(PrintDocument(title: "X", lines: []))
        #expect(printer.received.count == 2)
        #expect(await ReceiptPrinter(connection: printer).status() == .ready)
    }

    @Test("Una stampante che smette di rispondere a metà si segnala")
    func lostDuringPrint() async {
        let printer = FakePrinter(replies: [ready])
        await #expect(throws: HardwareIssue.notReachable(endpoint: "finta")) {
            try await ReceiptPrinter(connection: printer).print(PrintDocument(title: "X", lines: []))
        }
    }

    @Test("In rete: domanda, stampa e conferma su un socket vero")
    func overTheNetwork() async throws {
        let server = FakeSocketServer { $0.suffix(3) == [0x10, 0x04, 0x04] ? [0x12, 0x12] : [] }
        try await ReceiptPrinter(host: "127.0.0.1:\(server.port)").print(PrintDocument(title: "RETE", lines: []))
        let text = String(decoding: server.received, as: UTF8.self)
        #expect(text.contains("RETE\n"))
        #expect(server.received.suffix(3) == [0x10, 0x04, 0x04])
    }

    @Test("Una stampante spenta non è raggiungibile")
    func unreachable() async {
        let printer = ReceiptPrinter(host: "127.0.0.1:1")
        #expect(await printer.status() == .unavailable(.notReachable(endpoint: "127.0.0.1:1")))
    }

    @Test("Il cassetto riceve l'impulso del suo linguaggio")
    func drawer() async throws {
        let epson = FakePrinter(), star = FakePrinter()
        try await ReceiptPrinter(connection: epson).openDrawer()
        try await ReceiptPrinter(connection: star, profile: .init(language: .star)).openDrawer()
        #expect(epson.received == [[0x1B, 0x70, 0x00, 0x32, 0xFA]])
        #expect(star.received == [[0x07]])
    }
}
