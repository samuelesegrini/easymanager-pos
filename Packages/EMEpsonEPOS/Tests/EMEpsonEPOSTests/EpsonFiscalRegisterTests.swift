import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMEpsonEPOS

func sampleReceipt() -> FiscalReceipt {
    FiscalReceipt(
        lines: [
            try! FiscalReceipt.Line(description: "Margherita", quantity: 2, unitPrice: Money(cents: 800), department: 1),
            try! FiscalReceipt.Line(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 2),
        ],
        payments: [.init(method: .contanti, amount: Money(cents: 1720))])
}

@Test func buildsAFiscalReceiptWithOneRowPerLine() throws {
    let xml = try FiscalXML.receipt(sampleReceipt())
    #expect(xml.contains("<beginFiscalReceipt"))
    #expect(xml.contains("<endFiscalReceipt"))
    #expect(xml.contains("description=\"Margherita\""))
    #expect(xml.contains("quantity=\"2\""))
    // Prezzo unitario col punto, non con la virgola.
    #expect(xml.contains("unitPrice=\"8.00\""))
    #expect(xml.contains("department=\"1\""))
}

/// I codici pagamento delle RT italiane, presi da due fonti che concordano: la
/// tabella Epson per l'Italia (0 contanti, 1 assegni, 2 elettronico, 3 ticket,
/// 4 ticket con numero, 5 non riscosso, 6 sconto a pagare) e il progetto
/// easymanager del 2023, che girava su una FP-81 vera.
///
/// Il caso che conta di più è il **non riscosso**: prima valeva 3, che è il
/// TICKET. Un conto sospeso sarebbe finito nella memoria fiscale come incassato
/// in buoni pasto invece che come corrispettivo non riscosso — cioè come soldi
/// entrati che non erano entrati.
@Test func nonRiscossoIsFiveNotThree() throws {
    let sospeso = FiscalReceipt(
        lines: [try! FiscalReceipt.Line(description: "Cena", quantity: 1,
                      unitPrice: Money(cents: 5000), department: 2)],
        payments: [.init(method: .nonRiscosso, amount: Money(cents: 5000))])
    let xml = try FiscalXML.receipt(sospeso)
    #expect(xml.contains("paymentType=\"5\""))
    #expect(!xml.contains("paymentType=\"3\""))
    #expect(xml.contains("Non riscosso"))
}

@Test func ticketIsThreeWithItsOwnDescriptor() throws {
    let buoni = FiscalReceipt(
        lines: [try! FiscalReceipt.Line(description: "Pranzo", quantity: 1,
                      unitPrice: Money(cents: 800), department: 2)],
        payments: [.init(method: .buonoPasto, amount: Money(cents: 800))])
    let xml = try FiscalXML.receipt(buoni)
    #expect(xml.contains("paymentType=\"3\""))
    #expect(xml.contains("index=\"1\""))
}

@Test func electronicUsesItsConfiguredDescriptor() throws {
    // Il progetto del 2023 mandava index 1 per l'elettronico su una FP vera;
    // prima qui era 0 per tutti.
    let carta = FiscalReceipt(
        lines: [try! FiscalReceipt.Line(description: "X", quantity: 1, unitPrice: Money(cents: 100), department: 1)],
        payments: [.init(method: .elettronico, amount: Money(cents: 100))])
    let xml = try FiscalXML.receipt(carta)
    #expect(xml.contains("paymentType=\"2\""))
    #expect(xml.contains("index=\"1\""))
}

@Test func cashKeepsTheFirstDescriptor() throws {
    #expect(try FiscalXML.receipt(sampleReceipt()).contains("paymentType=\"0\""))
    #expect(try FiscalXML.receipt(sampleReceipt()).contains("index=\"0\""))
}

@Test func mapsPaymentMethodsToEpsonCodes() throws {
    #expect(try FiscalXML.receipt(sampleReceipt()).contains("paymentType=\"0\""))

    let carta = FiscalReceipt(
        lines: [try! FiscalReceipt.Line(description: "X", quantity: 1, unitPrice: Money(cents: 100), department: 1)],
        payments: [.init(method: .elettronico, amount: Money(cents: 100))])
    #expect(try FiscalXML.receipt(carta).contains("paymentType=\"2\""))
}

@Test func escapesDescriptionsSoAQuoteCannotBreakTheDocument() throws {
    let receipt = FiscalReceipt(
        lines: [try! FiscalReceipt.Line(description: "Vino \"della casa\" & co", quantity: 1,
                      unitPrice: Money(cents: 500), department: 1)],
        payments: [.init(method: .contanti, amount: Money(cents: 500))])
    let xml = try FiscalXML.receipt(receipt)
    #expect(xml.contains("&quot;della casa&quot;"))
    #expect(xml.contains("&amp; co"))
}

@Test func readsTheDocumentNumberFromTheResponse() async throws {
    let response = """
    <response success="true" code="" status="0">
    <addInfo><fiscalReceiptNumber>0042</fiscalReceiptNumber>
    <fiscalReceiptDate>20/07/2026</fiscalReceiptDate></addInfo></response>
    """
    let server = try FakeEpsonServer(responding: response)
    defer { server.stop() }

    let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
    let outcome = try await rt.receipt(sampleReceipt())

    #expect(outcome.documentNumber == "0042")
    #expect(server.lastBody.contains("printRecItem"))
}

@Test func missingDocumentNumberIsAnErrorNotAFakeSuccess() async throws {
    // Senza numero di documento l'incasso non e' tracciabile: non si puo'
    // far finta che lo scontrino sia andato bene.
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareIssue.self) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func refusesToPretendAReceiptSucceededWhenTheDeviceSaysNo() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareIssue.paperOut) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func dailyCloseSendsAZReport() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalDevice(host: "127.0.0.1:\(server.port)")
    try await rt.dailyClose()
    #expect(server.lastBody.contains("printZReport"))
}

@Test func malformedFiscalHostIsAnErrorInsteadOfACrash() async {
    let rt = EpsonFiscalDevice(host: "bad host")
    await #expect(throws: HardwareIssue.misconfigured(endpoint: "bad host")) {
        _ = try await rt.receipt(sampleReceipt())
    }
}
