import EMHardwareKit
import EMHardwareKitTesting
import EMOrderTaking
import EMOrderTakingHardware
import Testing

@Suite("Order Taking hardware adapter")
struct HardwareOrderPrinterTests {
    @Test("Maps the feature ticket and routes it to its department")
    func mapsAndRoutesTicket() async throws {
        let hub = HardwareHub()
        let device = MockPrintDevice()
        try await hub.registerPrintDevice(device, department: "kitchen")
        let printer = HardwareOrderPrinter(hub: hub)
        let ticket = OrderPrintTicket(
            department: "kitchen",
            title: "TABLE 7",
            subtitle: "Alex · 20:14",
            lines: [
                .init(text: "Margherita", quantity: 2, emphasis: .big),
                .init(text: "No basil", emphasis: .small, indented: true),
            ],
            cutAtEnd: false
        )

        try await printer.print(ticket)

        #expect(await device.printedDocuments() == [
            PrintDocument(
                title: "TABLE 7",
                subtitle: "Alex · 20:14",
                lines: [
                    .init(text: "Margherita", quantity: 2, emphasis: .big),
                    .init(text: "No basil", emphasis: .small, indented: true),
                ],
                cutAtEnd: false
            ),
        ])
    }
}
