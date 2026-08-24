import Foundation
import EMCoreDomain

/// Lightweight host-owned snapshot shared with the widget process.
struct SalaSnapshot: Codable, Sendable, Equatable {
    let freeTables: Int
    let totalTables: Int
    let updatedAt: Date
}

enum SalaSnapshotStore {
    static let appGroup = "group.com.easymanager.app"
    private static let key = "sala.snapshot"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func snapshot(from statuses: [TableStatus], now: Date) -> SalaSnapshot {
        SalaSnapshot(
            freeTables: statuses.count { !$0.occupied },
            totalTables: statuses.count,
            updatedAt: now
        )
    }

    static func write(_ snapshot: SalaSnapshot) {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func read() -> SalaSnapshot? {
        guard let defaults, let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SalaSnapshot.self, from: data)
    }
}
