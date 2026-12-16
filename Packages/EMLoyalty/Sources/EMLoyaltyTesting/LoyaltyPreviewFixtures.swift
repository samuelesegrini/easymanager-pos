internal import Foundation
public import EMLoyalty

/// Clienti dimostrativi per preview, test e documentazione.
public extension CustomerPoints {
    static func preview(_ name: String, punti: Int, card: String? = "TESSERA-1") -> CustomerPoints {
        CustomerPoints(customerId: UUID(), name: name, cardCode: card,
                       contact: "\(name.lowercased())@example.com", punti: punti)
    }

    static let previewList: [CustomerPoints] = [
        .preview("Cliente Dev", punti: 120),
        .preview("Anna Verdi", punti: 8, card: "TESSERA-2"),
        .preview("Luca Neri", punti: 0, card: nil),
    ]
}
