import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

func sampleReceipt() -> FiscalReceipt {
    FiscalReceipt(
        lines: [
            .init(description: "Margherita", quantity: 2, unitPrice: Money(cents: 800), department: 1),
            .init(description: "Caffe", quantity: 1, unitPrice: Money(cents: 120), department: 2),
        ],
        payments: [.init(method: .contanti, amount: Money(cents: 1720))])
}

@Test func buildsAFiscalReceiptWithOneRowPerLine() {
    let xml = FiscalXML.receipt(sampleReceipt())
    #expect(xml.contains("<beginFiscalReceipt"))
    #expect(xml.contains("<endFiscalReceipt"))
    #expect(xml.contains("description=\"Margherita\""))
    #expect(xml.contains("quantity=\"2\""))
    // Prezzo unitario col punto, non con la virgola.
    #expect(xml.contains("unitPrice=\"8.00\""))
    #expect(xml.contains("department=\"1\""))
}

@Test func mapsPaymentMethodsToEpsonCodes() {
    #expect(FiscalXML.receipt(sampleReceipt()).contains("paymentType=\"0\""))

    let carta = FiscalReceipt(
        lines: [.init(description: "X", quantity: 1, unitPrice: Money(cents: 100), department: 1)],
        payments: [.init(method: .elettronico, amount: Money(cents: 100))])
    #expect(FiscalXML.receipt(carta).contains("paymentType=\"2\""))
}

@Test func escapesDescriptionsSoAQuoteCannotBreakTheDocument() {
    let receipt = FiscalReceipt(
        lines: [.init(description: "Vino \"della casa\" & co", quantity: 1,
                      unitPrice: Money(cents: 500), department: 1)],
        payments: [.init(method: .contanti, amount: Money(cents: 500))])
    let xml = FiscalXML.receipt(receipt)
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

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    let outcome = try await rt.receipt(sampleReceipt())

    #expect(outcome.documentNumber == "0042")
    #expect(server.lastBody.contains("printRecItem"))
}

@Test func missingDocumentNumberIsAnErrorNotAFakeSuccess() async throws {
    // Senza numero di documento l'incasso non e' tracciabile: non si puo'
    // far finta che lo scontrino sia andato bene.
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.self) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func refusesToPretendAReceiptSucceededWhenTheDeviceSaysNo() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.paperOut) { _ = try await rt.receipt(sampleReceipt()) }
}

@Test func dailyCloseSendsAZReport() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="0"/>"#)
    defer { server.stop() }

    let rt = EpsonFiscalRegister(host: "127.0.0.1:\(server.port)")
    try await rt.dailyClose()
    #expect(server.lastBody.contains("printZReport"))
}

@Test func malformedFiscalHostIsAnErrorInsteadOfACrash() async {
    let rt = EpsonFiscalRegister(host: "bad host")
    await #expect(throws: HardwareError.misconfigured(host: "bad host")) {
        _ = try await rt.receipt(sampleReceipt())
    }
}
