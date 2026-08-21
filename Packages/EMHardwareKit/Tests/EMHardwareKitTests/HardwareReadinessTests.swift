import Testing
@testable import EMHardwareKit

private struct DisplayOnlyDevice: HardwareDevice {
    let id = HardwareDeviceID("display")
    let role: HardwareRole = .customerDisplay
    let capabilities: Set<HardwareCapability> = [.customerDisplay]
}

@Suite("Readiness hardware")
struct HardwareReadinessTests {
    @Test func readinessIsReadyWhenAllRequirementsAreReady() async {
        let hub = HardwareHub()
        await hub.registerPrintDevice(MockPrintDevice(id: HardwareDeviceID("kitchen")), department: "cucina")
        await hub.registerPaymentDevice(MockPaymentDevice(id: HardwareDeviceID("pos")))

        let readiness = await hub.readiness(for: [
            .printDocument(department: "cucina"),
            .electronicPayment,
        ])

        #expect(readiness.isReady)
        #expect(readiness.blockingIssues.isEmpty)
        #expect(readiness.entries.map(\.deviceID) == [HardwareDeviceID("kitchen"), HardwareDeviceID("pos")])
    }

    @Test func readinessReportsMissingDeviceForRequiredRoleAndKey() async {
        let hub = HardwareHub()

        let readiness = await hub.readiness(for: .printDocument(department: "bar"))

        #expect(!readiness.isReady)
        #expect(readiness.issue == .missingDevice(role: .productionPrint, key: "bar"))
        #expect(readiness.deviceID == nil)
    }

    @Test func readinessReportsDeviceStatusIssue() async {
        let hub = HardwareHub()
        await hub.registerPrintDevice(
            MockPrintDevice(id: HardwareDeviceID("bar"), status: .unavailable(.paperOut)),
            department: "bar"
        )

        let readiness = await hub.readiness(for: .printDocument(department: "bar"))

        #expect(!readiness.isReady)
        #expect(readiness.deviceID == HardwareDeviceID("bar"))
        #expect(readiness.issue == .paperOut)
    }

    @Test func readinessReportsUnsupportedCapabilityOnMatchingDevice() async {
        let hub = HardwareHub()
        await hub.registerDevice(DisplayOnlyDevice(), key: "front")

        let requirement = HardwareReadinessRequirement(
            role: .customerDisplay,
            key: "front",
            capability: .barcodeScan
        )
        let readiness = await hub.readiness(for: requirement)

        #expect(!readiness.isReady)
        #expect(readiness.deviceID == HardwareDeviceID("display"))
        #expect(readiness.issue == .unsupportedCapability(.barcodeScan))
    }
}
