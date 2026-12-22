import Foundation
import EMCore
import EMCoreDomain

/// Il registro delle azioni sensibili, come superficie posseduta dall'app.
///
/// Sola lettura e solo per l'admin: il registro lo scrive il database, dentro
/// le stesse RPC che fanno l'azione (migrazione `00036`).
protocol ActionLogData: Sendable {
    func entries(from: Date, to: Date) async throws(AdminDataFailure) -> [ActionLogEntry]
}

struct EMCoreActionLogData: ActionLogData {
    let workforce: Workforce

    func entries(from: Date, to: Date) async throws(AdminDataFailure) -> [ActionLogEntry] {
        try await admin { try await workforce.actionLog(from: from, to: to) }
    }
}

#if DEBUG
extension ActionLogEntry {
    static func previewSerata(_ adesso: Date = Date()) -> [ActionLogEntry] {
        let mario = UUID(), anna = UUID()
        return [
            ActionLogEntry(id: 9, at: adesso.addingTimeInterval(-300), action: .annullamento,
                           staffId: anna, staffName: "Anna", stationRole: "cassa",
                           orderId: UUID(), amountCents: 18_000),
            ActionLogEntry(id: 8, at: adesso.addingTimeInterval(-900), action: .sconto,
                           staffId: anna, staffName: "Anna", stationRole: "cassa",
                           orderId: UUID(), amountCents: 500, detail: ["motivo": "Cliente abituale"]),
            ActionLogEntry(id: 7, at: adesso.addingTimeInterval(-1_800), action: .prezzoLibero,
                           staffId: mario, staffName: "Mario", stationRole: "sala",
                           orderId: UUID(), amountCents: 1_200, detail: ["piatto": "Fiorentina"]),
            ActionLogEntry(id: 6, at: adesso.addingTimeInterval(-3_600), action: .pinErrato,
                           staffId: mario, staffName: "Mario", stationRole: "sala",
                           orderId: nil, amountCents: nil),
            ActionLogEntry(id: 5, at: adesso.addingTimeInterval(-3_700), action: .turnoAperto,
                           staffId: anna, staffName: "Anna", stationRole: "cassa",
                           orderId: nil, amountCents: nil),
        ]
    }
}

struct PreviewActionLogData: ActionLogData {
    var voci = ActionLogEntry.previewSerata()
    var failure: AdminDataFailure?

    func entries(from: Date, to: Date) async throws(AdminDataFailure) -> [ActionLogEntry] {
        if let failure { throw failure }
        return voci
    }
}
#endif
