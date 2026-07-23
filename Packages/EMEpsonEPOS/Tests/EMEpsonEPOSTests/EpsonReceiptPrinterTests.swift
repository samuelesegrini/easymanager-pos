import Testing
import EMHardwareKit
@testable import EMEpsonEPOS

@Test func readsSuccessfulResponse() throws {
    try EPOSResponse.check(#"<response success="true" code="" status="252"/>"#)
}

@Test func mapsPaperOutToATypedError() {
    #expect(throws: HardwareError.paperOut) {
        try EPOSResponse.check(#"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    }
}

@Test func mapsCoverOpenToATypedError() {
    #expect(throws: HardwareError.coverOpen) {
        try EPOSResponse.check(#"<response success="false" code="EPTR_COVER_OPEN" status="4"/>"#)
    }
}

@Test func unknownFailureKeepsTheCodeVisible() {
    #expect(throws: HardwareError.self) {
        try EPOSResponse.check(#"<response success="false" code="SchemaError" status="0"/>"#)
    }
}

@Test(arguments: ["DeviceNotFound", "EPTR_AUTOMATICAL"])
func mapsBusyDeviceCodesToDeviceBusy(_ code: String) {
    #expect(throws: HardwareError.deviceBusy) {
        try EPOSResponse.check(#"<response success="false" code="\#(code)" status="0"/>"#)
    }
}

@Test func failureWithoutACodeIsStillRejectedNotIgnored() {
    // Senza codice non si tace: si segnala comunque il rifiuto, con un codice leggibile.
    #expect {
        try EPOSResponse.check(#"<response success="false" code="" status="0"/>"#)
    } throws: { error in
        guard case let HardwareError.rejected(code, _) = error else { return false }
        return code == "sconosciuto"
    }
}

@Test func garbageResponseIsReportedNotSwallowed() {
    #expect(throws: HardwareError.self) { try EPOSResponse.check("non e' xml") }
}

@Test func sendsTheJobAndAcceptsSuccess() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="true" code="" status="252"/>"#)
    defer { server.stop() }

    let printer = EpsonReceiptPrinter(host: "127.0.0.1:\(server.port)")
    try await printer.print(PrintJob(title: "TAVOLO 7", lines: [.init(text: "Diavola", quantity: 1)]))

    #expect(server.lastBody.contains("TAVOLO 7"))
    #expect(server.lastBody.contains("1 x Diavola"))
}

@Test func surfacesPaperOutFromTheDevice() async throws {
    let server = try FakeEpsonServer(responding: #"<response success="false" code="EPTR_REC_EMPTY" status="12"/>"#)
    defer { server.stop() }

    let printer = EpsonReceiptPrinter(host: "127.0.0.1:\(server.port)")
    await #expect(throws: HardwareError.paperOut) {
        try await printer.print(PrintJob(title: "T", lines: []))
    }
}

@Test func unreachableHostIsAnError() async throws {
    // Porta 9 (discard): nessuno risponde HTTP.
    let printer = EpsonReceiptPrinter(host: "127.0.0.1:9", timeout: 2)
    await #expect(throws: HardwareError.self) {
        try await printer.print(PrintJob(title: "T", lines: []))
    }
}

@Test func malformedHostIsAnErrorInsteadOfACrash() async {
    let printer = EpsonReceiptPrinter(host: "bad host")
    await #expect(throws: HardwareError.misconfigured(host: "bad host")) {
        try await printer.print(PrintJob(title: "T", lines: []))
    }
}
