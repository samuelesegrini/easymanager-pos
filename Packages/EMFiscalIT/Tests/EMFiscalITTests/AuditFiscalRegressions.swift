import Testing
import EMHardwareKit
import EMMoney
@testable import EMFiscalIT

// La regressione fiscale dell'audit del 22 agosto 2026: la readiness diceva
// «pronto» su una RT spenta, perché `status()` aveva un default ottimistico e il
// driver vero non la implementava.
@Suite("Regressioni dell'audit — fiscale")
struct AuditFiscalRegressions {
    @Test("Un dispositivo fiscale irraggiungibile non passa per pronto")
    func unreachableFiscalDeviceIsNotReady() async throws {
        struct EpsonShapedFiscalDevice: FiscalDevice {
            let id = HardwareDeviceID("epson-fiscal-10.0.0.6")
            var endpoint: HardwareEndpoint? { HardwareEndpoint(hostAndPort: "10.0.0.6") }

            func receipt(_ receipt: FiscalReceipt) async throws -> FiscalOutcome {
                throw HardwareIssue.notReachable(endpoint: "10.0.0.6")
            }
            func dailyClose() async throws {
                throw HardwareIssue.notReachable(endpoint: "10.0.0.6")
            }
            func status() async -> HardwareStatus {
                .unavailable(.notReachable(endpoint: "10.0.0.6"))
            }
        }

        let hub = HardwareHub()
        try await hub.registerFiscalDevice(EpsonShapedFiscalDevice())

        let readiness = await hub.readiness(for: [.fiscalSale])

        #expect(!readiness.isReady, "la cassa aprirebbe un incasso su una RT irraggiungibile")
    }
}
