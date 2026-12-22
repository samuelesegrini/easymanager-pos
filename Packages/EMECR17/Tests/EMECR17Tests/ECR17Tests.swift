import EMHardwareKit
import EMMoney
import Foundation
import Testing
@testable import EMECR17

private func device(
    _ terminal: FakeTerminal, mode: ECR17LRCMode = .standard,
    timeout: TimeInterval = 0.4, now: Date = Date()
) -> ECR17PaymentDevice {
    ECR17PaymentDevice(configuration: ECR17Configuration(
        host: "127.0.0.1:\(terminal.port)", terminalID: "12345678", lrcMode: mode,
        connectionTimeout: 1, paymentTimeout: timeout, inquiryTimeout: timeout
    ), now: { now })
}

@Suite("Protocollo 17: pagamento", .timeLimit(.minutes(1)))
struct ECR17PaymentTests {
    @Test("L'importo arriva in centesimi e l'approvazione porta il riferimento")
    func approval() async throws {
        let terminal = FakeTerminal([
            .expect, .send(Reply.ack), .send(Reply.progress), .send(Reply.approved()),
        ])
        let outcome = try await device(terminal).pay(Money(cents: 1250))

        #expect(outcome == .approved(reference: "STAN 001234 · AUT 654321"))
        let request = try #require(terminal.received.first)
        #expect(request.utf8.count == 167)
        #expect(request.hasPrefix("12345678" + "0P" + "00000001" + "0" + "00" + "0" + "0" + "00001250"))
        #expect(request.hasSuffix(" 00000000"))
    }

    @Test("Un rifiuto porta il motivo del terminale")
    func decline() async throws {
        let terminal = FakeTerminal([.expect, .send(Reply.ack), .send(Reply.declined("CARTA SCADUTA"))])
        #expect(try await device(terminal).pay(Money(cents: 100)) == .declined(reason: "CARTA SCADUTA"))
    }

    @Test("Le righe dello scontrino e i messaggi spezzati non confondono l'esito")
    func receiptLinesAndFragments() async throws {
        let answer = Reply.approved()
        let terminal = FakeTerminal([
            .expect, .send(Reply.ack),
            .send(Reply.frame("123456780S" + "RIGA DI SCONTRINO")),
            .send(Array(answer.prefix(20))), .pause(milliseconds: 40), .send(Array(answer.dropFirst(20))),
        ])
        guard case .approved = try await device(terminal).pay(Money(cents: 100)) else {
            Issue.record("l'esito c'era")
            return
        }
    }

    @Test("Un silenzio dopo l'invio è incerto, e l'importo parte una volta sola")
    func silenceIsUncertain() async throws {
        let terminal = FakeTerminal([.expect])
        let outcome = try await device(terminal).pay(Money(cents: 100))
        #expect(outcome == .uncertain(reason: "nessuna risposta dal POS"))
        #expect(terminal.received.count == 1)
    }

    @Test("Una connessione caduta dopo l'invio è incerta")
    func dropIsUncertain() async throws {
        let terminal = FakeTerminal([.expect, .send(Reply.ack), .close])
        guard case .uncertain = try await device(terminal).pay(Money(cents: 100)) else {
            Issue.record("il cliente può aver pagato")
            return
        }
    }

    @Test("I messaggi di attesa fanno ripartire il tempo")
    func progressExtendsTheWait() async throws {
        let terminal = FakeTerminal([
            .expect, .send(Reply.ack), .pause(milliseconds: 250), .send(Reply.progress),
            .pause(milliseconds: 250), .send(Reply.approved()),
        ])
        guard case .approved = try await device(terminal).pay(Money(cents: 100)) else {
            Issue.record("il terminale era vivo")
            return
        }
    }

    @Test("Un messaggio dichiarato guasto si rimanda, e dopo tre volte si può riprovare")
    func refusals() async throws {
        let recovering = FakeTerminal([
            .expect, .send(Reply.nak), .expect, .send(Reply.ack), .send(Reply.approved()),
        ])
        guard case .approved = try await device(recovering).pay(Money(cents: 100)) else {
            Issue.record("il secondo invio era buono")
            return
        }
        #expect(recovering.received.count == 2)

        let refusing = FakeTerminal([
            .expect, .send(Reply.nak), .expect, .send(Reply.nak), .expect, .send(Reply.nak),
        ])
        await #expect(throws: HardwareIssue.self) { _ = try await device(refusing).pay(Money(cents: 100)) }
    }

    @Test("Un terminale spento lancia: l'importo non è mai partito")
    func unreachable() async {
        let closed = ECR17PaymentDevice(configuration: ECR17Configuration(
            host: "127.0.0.1:1", terminalID: "1", connectionTimeout: 0.5
        ))
        await #expect(throws: HardwareIssue.notReachable(endpoint: "127.0.0.1:1")) {
            _ = try await closed.pay(Money(cents: 100))
        }
        #expect(await closed.status() == .unavailable(.notReachable(endpoint: "127.0.0.1:1")))
    }

    @Test("Un importo o un codice fuori formato si ferma prima della rete", arguments: [0, -5, 100_000_000])
    func validation(cents: Int) async {
        let device = ECR17PaymentDevice(configuration: ECR17Configuration(host: "127.0.0.1:1", terminalID: "1"))
        await #expect {
            _ = try await device.pay(Money(cents: cents))
        } throws: { error in
            guard case .rejected("amount-out-of-range", _) = error as? HardwareIssue else { return false }
            return true
        }
        #expect(throws: HardwareIssue.self) {
            _ = try ECR17Request.status(ECR17Configuration(host: "h", terminalID: "ABC"))
        }
    }

    @Test("Ogni modo di calcolare il controllo si parla con se stesso", arguments: ECR17LRCMode.allCases)
    func lrcModes(mode: ECR17LRCMode) async throws {
        let terminal = FakeTerminal([.expect, .send(Reply.approved(mode: mode))])
        guard case .approved = try await device(terminal, mode: mode).pay(Money(cents: 100)) else {
            Issue.record("modo \(mode)")
            return
        }
    }

    @Test("Un esito che non si conosce non è un rifiuto")
    func unknownResult() async throws {
        let terminal = FakeTerminal([.expect, .send(Reply.frame("123456780E" + "77"))])
        #expect(try await device(terminal).pay(Money(cents: 100)) == .uncertain(reason: "esito 77"))
    }
}

@Suite("Protocollo 17: domande", .timeLimit(.minutes(1)))
struct ECR17InquiryTests {
    @Test("L'ultimo esito porta l'ora del gestore")
    func lastPayment() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 13)))
        let terminal = FakeTerminal([.expect, .send(Reply.ack), .send(Reply.approved())])

        let record = try #require(try await device(terminal, now: now).lastPayment())

        #expect(record.outcome == .approved(reference: "STAN 001234 · AUT 654321"))
        #expect(record.completedAt == calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12, minute: 30)))
        #expect(terminal.received == ["12345678" + "0G" + "00000001" + "0" + "000"])
    }

    @Test("A Capodanno il giorno 365 è dell'anno prima")
    func yearBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Rome"))
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 5)))
        let text = String(repeating: "0", count: 40) + "3652358"
        let date = ECR17Message(bytes: Array(text.utf8)).completedAt(now: now, calendar: calendar)
        #expect(date == calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 58)))
    }

    @Test("Un campo ora vuoto o assurdo non diventa una data", arguments: ["       ", "3672358", "0012460", ""])
    func badDates(raw: String) {
        let message = ECR17Message(bytes: Array((String(repeating: "0", count: 40) + raw).utf8))
        #expect(message.completedAt(now: Date(), calendar: Calendar(identifier: .gregorian)) == nil)
    }

    @Test("Lo stato si legge senza muovere denaro")
    func status() async {
        let terminal = FakeTerminal([.expect, .send(Reply.ack), .send(Reply.frame("123456780s"))])
        #expect(await device(terminal).status() == .ready)
        #expect(terminal.received == ["123456780s"])
    }

    @Test("Un rumore senza fine non riempie la memoria")
    func overflow() {
        var codec = ECR17Codec(mode: .standard)
        codec.append([ECR17Codec.stx] + [UInt8](repeating: 65, count: 5000))
        #expect(codec.next() == .corrupted)
        #expect(codec.next() == nil)
    }
}
