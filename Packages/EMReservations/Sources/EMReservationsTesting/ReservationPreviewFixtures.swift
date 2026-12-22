public import Foundation
public import EMReservations

/// Prenotazioni dimostrative per preview, test e documentazione.
public extension Reservation {
    static func preview(_ name: String, at start: Date, hours: Double = 2,
                        covers: Int = 2, table: String? = "1",
                        status: ReservationStatus = .attesa) -> Reservation {
        Reservation(id: UUID(), customerName: name, phone: "333 1234567",
                    startsAt: start, endsAt: start.addingTimeInterval(hours * 3600),
                    covers: covers, tableId: table == nil ? nil : UUID(),
                    tableName: table, status: status, note: nil,
                    customerId: nil, orderId: nil)
    }

    static var previewSera: [Reservation] {
        let base = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: Date()) ?? Date()
        return [
            .preview("Rossi", at: base, covers: 4, table: "1"),
            .preview("Bianchi", at: base.addingTimeInterval(1800), covers: 2, table: "2",
                     status: .confermata),
            .preview("Verdi", at: base.addingTimeInterval(3600), covers: 6, table: nil),
            .preview("Neri", at: base.addingTimeInterval(5400), covers: 2, table: "D1",
                     status: .arrivata),
            .preview("Gallo", at: base.addingTimeInterval(5400), covers: 3, table: "4",
                     status: .disdetta),
        ]
    }
}
