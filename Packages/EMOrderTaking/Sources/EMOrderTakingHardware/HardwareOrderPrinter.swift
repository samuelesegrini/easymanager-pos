public import EMHardwareKit
public import EMOrderTaking

/// Routes Order Taking tickets through HardwareKit's per-device lane.
public struct HardwareOrderPrinter: OrderPrinting {
    private let hub: HardwareHub

    public init(hub: HardwareHub) {
        self.hub = hub
    }

    public func print(_ ticket: OrderPrintTicket) async throws {
        try await hub.print(
            PrintDocument(
                title: ticket.title,
                subtitle: ticket.subtitle,
                lines: ticket.lines.map { line in
                    PrintDocument.Line(
                        text: line.text,
                        quantity: line.quantity,
                        emphasis: hardwareEmphasis(line.emphasis),
                        indented: line.indented
                    )
                },
                cutAtEnd: ticket.cutAtEnd
            ),
            department: ticket.department
        )
    }

    private func hardwareEmphasis(
        _ emphasis: OrderPrintTicket.Emphasis
    ) -> PrintDocument.Emphasis {
        switch emphasis {
        case .normal: .normal
        case .big: .big
        case .small: .small
        }
    }
}
