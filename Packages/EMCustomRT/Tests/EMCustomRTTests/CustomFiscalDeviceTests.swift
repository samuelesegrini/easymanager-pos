import EMFiscalIT
import EMHardwareKit
import EMMoney
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Synchronization
import Testing
@testable import EMCustomRT

/// Una RT Custom finta: conserva le richieste e risponde secondo copione.
private final class FakeCustom: Sendable {
    private let state: Mutex<(requests: [URLRequest], replies: [CustomFiscalDevice.Response])>

    init(_ bodies: String..., code: Int = 200) {
        state = Mutex(([], bodies.map { .init(statusCode: code, body: $0) }))
    }

    var requests: [URLRequest] { state.withLock { $0.requests } }
    var bodies: [String] { requests.map { String(decoding: $0.httpBody ?? Data(), as: UTF8.self) } }

    func device(serial: String? = "STMTE500432", host: String = "192.0.2.9") -> CustomFiscalDevice {
        CustomFiscalDevice(host: host, serialNumber: serial) { request in
            try self.state.withLock {
                $0.requests.append(request)
                guard !$0.replies.isEmpty else { throw URLError(.timedOut) }
                return $0.replies.removeFirst()
            }
        }
    }
}

@Suite("RT Custom")
struct CustomFiscalDeviceTests {
    private static let issued = """
        <?xml version="1.0" encoding="utf-8"?><response success="true" status="0"><addInfo>
        <receiptStep>0</receiptStep><nClose>0972</nClose><fiscalDoc>0003</fiscalDoc></addInfo></response>
        """
    private static let refused = #"<response success="false" status="46"><addInfo><receiptStep>2</receiptStep></addInfo></response>"#
    private static let ok = #"<response success="true" status="0"><addInfo></addInfo></response>"#

    private func receipt(
        customer: FiscalCustomerData? = nil, payment: PaymentMethod = .elettronico
    ) throws -> FiscalReceipt {
        FiscalReceipt(
            lines: [
                try .init(description: "Pizza \"4\" & birra", quantity: 2, unitPrice: Money(cents: 850), department: 2),
                try .init(description: "Sconto", quantity: 1, unitPrice: Money(cents: -200), department: 2),
            ],
            payments: [.init(method: payment, amount: Money(cents: 1500))],
            customer: customer
        )
    }

    @Test("La riga porta il suo totale, e la quantità sta nella descrizione")
    func sale() async throws {
        let rt = FakeCustom(Self.issued)
        let outcome = try await rt.device().receipt(receipt())
        #expect(outcome.documentNumber == "0972-0003")
        #expect(outcome.zNumber == "0972")
        let body = try #require(rt.bodies.first)
        #expect(body.contains(#"<printRecItem description="2 x Pizza &quot;4&quot; &amp; birra" unitPrice="1700" department="2" />"#))
        #expect(body.contains(#"<printRecItemAdjustment description="Sconto" department="2" amount="200" adjustmentType="3" />"#))
        #expect(body.contains(#"<printRecTotal description="Elettronico" payment="1500" paymentType="3" />"#))
        #expect(!body.contains("quantity"))
    }

    @Test("La matricola è anche l'accesso")
    func credentials() async throws {
        let rt = FakeCustom(Self.issued)
        _ = try await rt.device().receipt(receipt())
        let request = try #require(rt.requests.first)
        #expect(request.url?.absoluteString == "http://192.0.2.9/xml/printer.htm")
        #expect(request.value(forHTTPHeaderField: "Authorization")
            == "Basic " + Data("STMTE500432:STMTE500432".utf8).base64EncodedString())
    }

    @Test("Con https davanti si parla cifrati, e l'identificativo non cambia")
    func https() async throws {
        let rt = FakeCustom(Self.ok)
        let device = rt.device(host: "https://192.0.2.9")
        #expect(await device.status() == .ready)
        #expect(rt.requests.first?.url?.scheme == "https")
        #expect(device.id == rt.device().id)
    }

    @Test("La lotteria va prima delle righe, il codice fiscale dopo")
    func customer() throws {
        let lottery = try CustomXML.receipt(receipt(customer: .lottery("ABCD1234")), profile: .customXML)
        let tax = try CustomXML.receipt(receipt(customer: .taxCode("RSSMRA00A01G337P")), profile: .customXML)
        let code = try #require(lottery.range(of: "setLotteryCode")), item = try #require(lottery.range(of: "printRecItem"))
        #expect(code.lowerBound < item.lowerBound)
        let message = try #require(tax.range(of: "RSSMRA00A01G337P")), total = try #require(tax.range(of: "printRecTotal"))
        #expect(message.lowerBound < total.lowerBound)
    }

    @Test("Un documento rimasto aperto si annulla e si segnala")
    func resetsOpenDocument() async throws {
        let rt = FakeCustom(Self.refused, Self.ok)
        await #expect(throws: HardwareIssue.self) { try await rt.device().receipt(receipt()) }
        #expect(rt.bodies.last?.contains("resetPrinter") == true)
    }

    @Test("Aperto anche se la RT dice di sì: non è uno scontrino")
    func openDespiteSuccess() async throws {
        let rt = FakeCustom(#"<response success="true" status="0"><addInfo><receiptStep>1</receiptStep></addInfo></response>"#, Self.ok)
        await #expect(throws: HardwareIssue.rejected(
            code: "custom-0", message: "la RT Custom non ha chiuso il documento, che è stato annullato"
        )) { try await rt.device().receipt(receipt()) }
    }

    @Test("Una risposta persa non è un rifiuto")
    func lostReply() async throws {
        let rt = FakeCustom()
        await #expect(throws: HardwareIssue.notReachable(endpoint: "192.0.2.9")) {
            try await rt.device().receipt(receipt())
        }
        #expect(rt.requests.count == 1)
    }

    @Test("Senza numero non è un esito")
    func missingNumber() async {
        await #expect(throws: HardwareIssue.malformedResponse("manca il numero del documento")) {
            try await FakeCustom(Self.ok).device().receipt(receipt())
        }
    }

    @Test("Il reso richiama l'originale")
    func refund() async throws {
        let rt = FakeCustom(Self.issued)
        let refund = FiscalRefund(
            lines: [try .init(description: "Pizza", quantity: 1, unitPrice: Money(cents: 850), department: 2)],
            originalDocumentNumber: "42-7", originalDate: Date(timeIntervalSince1970: 1_798_000_000)
        )
        _ = try await rt.device().refund(refund)
        let body = try #require(rt.bodies.first)
        #expect(body.contains(#"<beginRtDocRefund docRefZ="0042" docRefNumber="0007" docDate="231226" checkOnly="0" fiscalSerial="STMTE500432" />"#))
        #expect(body.contains(#"payment="850" paymentType="1""#))
    }

    @Test("Un numero senza chiusura non basta per il reso", arguments: ["0007", "", "42-", "a-b"])
    func refundNumber(number: String) async throws {
        let rt = FakeCustom(Self.issued)
        await #expect(throws: HardwareIssue.self) {
            try await rt.device().refund(FiscalRefund(lines: [], originalDocumentNumber: number, originalDate: Date()))
        }
        #expect(rt.requests.isEmpty)
    }

    @Test("Senza matricola niente resi, e lo si dichiara prima")
    func withoutSerial() async {
        let device = FakeCustom().device(serial: nil)
        #expect(!device.capabilities.contains(.fiscalRefund))
        await #expect(throws: HardwareIssue.self) {
            try await device.refund(FiscalRefund(lines: [], originalDocumentNumber: "1-1", originalDate: Date()))
        }
    }

    @Test("Il non riscosso si rifiuta prima di partire")
    func unsupportedPayment() async throws {
        let rt = FakeCustom(Self.issued)
        await #expect(throws: HardwareIssue.self) { try await rt.device().receipt(receipt(payment: .nonRiscosso)) }
        #expect(rt.requests.isEmpty)
    }

    @Test("Chiusura, rapporto X e cassetto")
    func reports() async throws {
        let rt = FakeCustom(Self.ok, Self.ok, Self.ok)
        try await rt.device().dailyClose()
        try await rt.device().interimReport()
        try await rt.device().openDrawer()
        #expect(rt.bodies[0].contains("printZReport") && rt.bodies[0].contains("30000"))
        #expect(rt.requests[0].timeoutInterval > 30)
        #expect(rt.bodies[1].contains("printXReport"))
        #expect(rt.bodies[2].contains("openDrawer"))
    }

    @Test("Una matricola sbagliata si riconosce")
    func wrongSerial() async {
        let status = await FakeCustom("no", code: 401).device().status()
        guard case .unavailable(.rejected("custom-access", _)) = status else {
            Issue.record("stato inatteso: \(status)")
            return
        }
    }
}
