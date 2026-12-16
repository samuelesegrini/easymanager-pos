import Foundation
import Testing
import EMHardwareKit
import EMMoney
import EMFiscalITTesting
@testable import EMFiscalIT

@Suite("Operazioni fiscali sull'hub")
struct FiscalHubOperationsTests {
    @Test func hubFiscalIssueUsesRegisteredFiscalDevice() async throws {
        let hub = HardwareHub()
        let fiscal = MockFiscalDevice(documentPrefix: "FISC")
        let receipt = FiscalReceipt(
            lines: [try .init(description: "Pane", quantity: 2, unitPrice: Money(cents: 150), department: 1)],
            payments: [.init(method: .contanti, amount: Money(cents: 300))]
        )
        try await hub.registerFiscalDevice(fiscal)

        let outcome = try await hub.issue(.sale(receipt))

        #expect(outcome.documentNumber == "FISC-1")
        #expect(await fiscal.issuedDocuments() == [.sale(receipt)])
    }
}

@Suite("Rapporto X e chiusura sull'hub")
struct FiscalReportsOnHubTests {
    @Test func hubRunsInterimReportAndDailyCloseOnTheFiscalDevice() async throws {
        let hub = HardwareHub()
        let fiscal = MockFiscalDevice()
        try await hub.registerFiscalDevice(fiscal)

        try await hub.interimReport()
        try await hub.dailyClose()

        #expect(await fiscal.interimReportCount() == 1)
        #expect(await fiscal.dailyCloseCount() == 1)
    }

    @Test func aDriverWithoutXReportRefusesIt() async throws {
        struct SoloVendite: FiscalDevice {
            let id = HardwareDeviceID("solo-vendite")
            func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
                FiscalOutcome(documentNumber: "1")
            }
            func dailyClose() async throws {}
            func status() async -> HardwareStatus { .ready }
        }
        let hub = HardwareHub()
        try await hub.registerFiscalDevice(SoloVendite())
        await #expect(throws: HardwareIssue.rejected(code: "no-x-report",
                                                     message: "questo dispositivo non stampa il rapporto X")) {
            try await hub.interimReport()
        }
    }

    @Test func profileFillsReferencesWithRomeDates() {
        let profilo = FiscalDeviceProfile(operatorID: "1", paymentCodes: [:])
        // 2026-08-06 22:30 UTC è già il 7 a Roma.
        let istante = Date(timeIntervalSince1970: 1_786_055_400)
        #expect(profilo.settlementMessage(documentNumber: "0042", date: istante) == "SALDO DOC 0042 DEL 07/08/2026")
        #expect(profilo.withOperator("3").operatorID == "3")
    }
}
