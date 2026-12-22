import EMFiscalIT
import EMHardwareKit
import EMHardwareKitTesting
import EMMoney
import Foundation
import Testing
@testable import EMXonXoff

/// Un filo che risponde secondo copione e annota l'ordine delle cose.
private final class ScriptedLink: XonXoffLink {
    private(set) var log: [String] = []
    private var replies: [[UInt8]?]

    init(_ replies: [[UInt8]?]) { self.replies = replies }

    func send(_ bytes: [UInt8]) { log.append(String(decoding: bytes, as: UTF8.self)) }

    func receive(until deadline: ContinuousClock.Instant) -> [UInt8]? {
        log.append("ascolta")
        return replies.isEmpty ? nil : replies.removeFirst()
    }
}

@Suite("RT XON/XOFF")
struct XonXoffFiscalDeviceTests {
    private func receipt(
        discount: Bool = false, customer: FiscalCustomerData? = nil, payment: PaymentMethod = .contanti
    ) throws -> FiscalReceipt {
        var lines = [try FiscalReceipt.Line(
            description: "Caffè \"speciale\"", quantity: 2, unitPrice: Money(cents: 150), department: 1
        )]
        if discount {
            lines.append(try .init(description: "Sconto", quantity: 1, unitPrice: Money(cents: -50), department: 1))
        }
        return FiscalReceipt(
            lines: lines,
            payments: [.init(method: payment, amount: Money.sum(lines.map(\.total)) ?? .zero)],
            customer: customer
        )
    }

    private static func confirmation(_ text: String) -> [UInt8] { [0x02] + Array((text + "7A").utf8) + [0x03] }

    /// Una RT che conferma quando arriva un pagamento o una chiusura.
    private func register(_ confirmation: String) -> FakeSocketServer {
        FakeSocketServer { [84, 70].contains($0.last) ? Self.confirmation(confirmation) : [] }
    }

    private func device(
        _ server: FakeSocketServer, _ profile: XonXoffProfile = .epson, timeout: Duration = .seconds(5)
    ) -> XonXoffFiscalDevice {
        XonXoffFiscalDevice(host: "127.0.0.1:\(server.port)", profile: profile, confirmationTimeout: timeout)
    }

    @Test("Uno scontrino Epson completo")
    func epsonReceipt() throws {
        let commands = try XonXoffCommands.receipt(
            receipt(discount: true, customer: .lottery("ABCD1234"), payment: .elettronico), profile: .epson
        )
        #expect(commands == ["K", "\"Caffe 'speciale'\"2*150H1R", "50H1r3M", "\"ABCD1234\"@39F", "250H201T"])
    }

    @Test("La conferma dà il numero del documento")
    func confirmed() async throws {
        let server = register("22-12-2026 13:05 0042")
        let outcome = try await device(server).receipt(receipt())
        #expect(outcome.documentNumber == "0042")
        #expect(outcome.zNumber == nil)
        #expect(String(decoding: server.received, as: UTF8.self) == "K\"Caffe 'speciale'\"2*150H1R300H1T")
    }

    @Test("La conferma EDIT ha il prefisso, e vuole una risposta")
    func editConfirmation() async throws {
        let server = register("22-12-2026 13:05 SC.0007")
        let outcome = try await device(server, .edit).receipt(receipt())
        #expect(outcome.documentNumber == "0007")
        for _ in 0..<100 where server.received.last != 0x06 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(server.received.last == 0x06)
    }

    @Test("Senza conferma non si sa: né emesso né rifiutato")
    func unconfirmed() async throws {
        let server = FakeSocketServer { _ in [] }
        do {
            _ = try await device(server, timeout: .milliseconds(200)).receipt(receipt())
            Issue.record("uno scontrino non confermato è passato per emesso")
        } catch HardwareIssue.malformedResponse {
            // È l'errore che la cassa traduce in «guarda se è uscito».
        }
    }

    @Test("Con XOFF si aspetta XON prima di mandare il resto")
    func pausesOnXOFF() throws {
        let link = ScriptedLink([nil, [0x13], [0x11]])
        var session = XonXoffSession(link: link, host: "finta", stall: .seconds(1))
        try session.send("K")
        try session.send("100H1R")
        #expect(link.log == ["ascolta", "K", "ascolta", "ascolta", "100H1R"])
    }

    @Test("Una RT che non riparte ferma lo scontrino, senza mandare altro")
    func stalledRegister() throws {
        let link = ScriptedLink([[0x13], nil])
        var session = XonXoffSession(link: link, host: "finta", stall: .zero)
        #expect(throws: HardwareIssue.self) { try session.send("100H1R") }
        #expect(link.log == ["ascolta", "ascolta"])
    }

    @Test("Quello che il dialetto non sa scrivere si rifiuta prima di partire")
    func editLimits() throws {
        let cases = [
            try receipt(discount: true), try receipt(customer: .lottery("ABCD1234")), try receipt(payment: .elettronico),
        ]
        for receipt in cases {
            #expect(throws: HardwareIssue.self) { try XonXoffCommands.receipt(receipt, profile: .edit) }
        }
        let commands = try XonXoffCommands.receipt(
            receipt(payment: .elettronico), profile: .edit.withCardPayment(code: 2)
        )
        #expect(commands.last == "300H2T")
    }

    @Test("Un codice cliente non può contenere comandi")
    func customerInjection() throws {
        #expect(throws: HardwareIssue.self) {
            try XonXoffCommands.receipt(receipt(customer: .taxCode("A\"1F")), profile: .epson)
        }
    }

    @Test("La chiusura solo dove la RT la conferma")
    func dailyClose() async throws {
        let server = register("22-12-2026 23:55 0099")
        try await device(server).dailyClose()
        #expect(String(decoding: server.received, as: UTF8.self) == "K1F")
        #expect(!device(server, .edit).capabilities.contains(.fiscalDailyClose))
        await #expect(throws: HardwareIssue.self) { try await device(server, .edit).dailyClose() }
    }

    @Test("Una RT spenta non è raggiungibile")
    func unreachable() async {
        let device = XonXoffFiscalDevice(host: "127.0.0.1:1", profile: .epson)
        #expect(await device.status() == .unavailable(.notReachable(endpoint: "127.0.0.1:1")))
    }

    @Test("Conferme illeggibili", arguments: ["", "ciao", "22-12-2026 13:05 "])
    func unreadableConfirmation(text: String) {
        #expect(XonXoffConfirmation(in: Self.confirmation(text)) == nil)
    }
}
