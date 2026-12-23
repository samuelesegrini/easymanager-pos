import Foundation
import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMEpsonEPOS

/// Il reso: un documento che ne rettifica un altro, non una cancellazione.
@Suite("Reso merce")
struct EpsonRefundTests {
    private func reso() -> FiscalRefund {
        FiscalRefund(
            lines: [try! FiscalReceipt.Line(description: "Vino della casa", quantity: 1,
                          unitPrice: Money(cents: 1200), department: 3)],
            originalDocumentNumber: "0042",
            originalDate: DateComponents(
                calendar: Calendar(identifier: .gregorian),
                timeZone: TimeZone(identifier: "Europe/Rome"),
                year: 2026, month: 8, day: 1).date!)
    }

    @Test("Il reso porta le righe rese e il riferimento all'originale")
    func buildsRefundRows() throws {
        let xml = try FiscalXML.refund(reso())
        #expect(xml.contains("<printRecRefund"))
        #expect(xml.contains("description=\"Vino della casa\""))
        #expect(xml.contains("unitPrice=\"12.00\""))
        #expect(xml.contains("department=\"3\""))
        // Senza il riferimento al documento originale non e' un reso, e' una
        // vendita negativa: la RT lo rifiuta e l'Agenzia delle Entrate pure.
        #expect(xml.contains("0042"))
        #expect(xml.contains("01/08/2026"))
    }

    @Test("La data dell'originale non dipende dalla lingua del dispositivo")
    func dateIsStable() throws {
        // Un formattatore che segue la lingua di sistema scriverebbe 8/1/2026 su
        // un iPad inglese, e la RT rifiuterebbe il riferimento.
        #expect(try FiscalXML.refund(reso()).contains("01/08/2026"))
    }

    @Test("Il totale di un reso è la somma delle righe rese")
    func totalIsTheSumOfLines() {
        #expect(reso().total == Money(cents: 1200))
    }

    @Test("Un reso accettato torna col suo numero di documento")
    func readsRefundDocumentNumber() async throws {
        let server = try FakeEpsonServer(responding: """
        <response success="true" code="" status="0">
        <addInfo><fiscalReceiptNumber>0100</fiscalReceiptNumber></addInfo></response>
        """)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        #expect(try await rt.refund(reso()).documentNumber == "0100")
    }

    @Test("Una RT che rifiuta il reso solleva, e nessuno registra niente")
    func refusedRefundThrows() async throws {
        let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        await #expect(throws: HardwareIssue.paperOut) { _ = try await rt.refund(reso()) }
    }

    @Test("Un reso senza numero di documento è un errore, non un finto successo")
    func missingNumberThrows() async throws {
        let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
        defer { server.stop() }

        let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
        await #expect(throws: HardwareIssue.self) { _ = try await rt.refund(reso()) }
    }

    @Test("Il saldo di un non riscosso richiama il documento originale")
    func settlementRecallsTheOriginal() throws {
        // Per una prestazione di servizi il momento impositivo IVA e' il
        // pagamento: alla riscossione va emesso un secondo documento che
        // richiama gli estremi del primo (circolare AdE 3/E del 21/02/2020).
        let saldo = FiscalReceipt(
            lines: [try! FiscalReceipt.Line(description: "Coperto", quantity: 1,
                          unitPrice: Money(cents: 650), department: 2)],
            payments: [.init(method: .contanti, amount: Money(cents: 650))],
            reference: .init(documentNumber: "0042",
                             date: DateComponents(
                                calendar: Calendar(identifier: .gregorian),
                                timeZone: TimeZone(identifier: "Europe/Rome"),
                                year: 2026, month: 8, day: 1).date!))
        let xml = try FiscalXML.receipt(saldo)
        #expect(xml.contains("SALDO DOC 0042"))
        #expect(xml.contains("01/08/2026"))
        #expect(xml.contains("<printRecMessage"))
    }

    @Test("Uno scontrino normale non richiama niente")
    func plainReceiptHasNoReference() throws {
        #expect(try !FiscalXML.receipt(sampleReceipt()).contains("<printRecMessage"))
    }

    @Test("Un driver che non sa fare resi lo dice invece di fingere")
    func defaultRefusesHonestly() async throws {
        struct MutoRT: FiscalDevice {
            func receipt(_ r: FiscalReceipt) async throws -> FiscalOutcome {
                FiscalOutcome(documentNumber: "1")
            }
            func dailyClose() async throws {}
            // `checkHealth()` non esiste più: al suo posto c'è `status()`, che è
            // un requisito del protocollo e quindi si dispatcha davvero.
            let id = HardwareDeviceID("muto")
            func status() async -> HardwareStatus { .ready }
        }
        await #expect(throws: HardwareIssue.self) { _ = try await MutoRT().refund(reso()) }
    }
}
