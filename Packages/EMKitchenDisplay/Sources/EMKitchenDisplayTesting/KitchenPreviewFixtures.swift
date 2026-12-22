public import Foundation
public import EMKitchenDisplay

/// Righe di cucina dimostrative per preview, test e documentazione.
public extension KitchenLine {
    static func preview(
        _ item: String,
        qty: Int = 1,
        status: OrderLineStatus = .inviata,
        course: Int = 1,
        ageSeconds: TimeInterval = 0,
        table: String? = "12",
        note: String? = nil,
        department: String = "cucina",
        order: UUID = UUID(),
        parent: UUID? = nil,
        held: Bool = false
    ) -> KitchenLine {
        KitchenLine(
            id: UUID(), orderId: order, itemName: item, quantity: qty,
            variants: [], note: note, department: department, course: course,
            status: status, createdAt: Date(timeIntervalSinceNow: -ageSeconds),
            channel: .sala, orderOpenedAt: Date(timeIntervalSinceNow: -ageSeconds),
            tableName: table, parentLineId: parent, isHeld: held
        )
    }

    static let previewList: [KitchenLine] = [
        .preview("Margherita", qty: 2),
        .preview("Diavola", status: .inPreparazione, ageSeconds: 520),
        .preview("Frittura", qty: 3, ageSeconds: 950, table: "7"),
        .preview("Tagliata", course: 2, table: "9", held: true),
    ]
}
