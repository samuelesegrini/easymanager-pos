import Foundation

/// Un'istantanea leggera dello stato della sala, condivisa con il widget.
///
/// Il widget gira in un processo separato e non ha la sessione Supabase: non può
/// interrogare `table_status` da solo. L'app calcola questa istantanea e la
/// deposita nell'App Group condiviso; il widget la legge e la mostra.
public struct SalaSnapshot: Codable, Sendable, Equatable {
    /// Quanti tavoli sono liberi.
    public let freeTables: Int
    /// Quanti tavoli in totale.
    public let totalTables: Int
    /// Quando l'istantanea è stata scattata.
    public let updatedAt: Date

    public init(freeTables: Int, totalTables: Int, updatedAt: Date) {
        self.freeTables = freeTables
        self.totalTables = totalTables
        self.updatedAt = updatedAt
    }
}

/// Il ponte tra app e widget: calcola, scrive e legge la ``SalaSnapshot`` nell'App Group.
///
/// Se l'App Group non è configurato (capability non ancora abilitata), le scritture
/// e le letture sono no-op invece di crashare: il widget mostra lo stato vuoto.
public enum SalaSnapshotStore {
    /// L'App Group condiviso tra app ed estensione widget. Va abilitato nelle
    /// capability di entrambi i target con questo stesso identificativo.
    public static let appGroup = "group.com.easymanager.app"
    private static let key = "sala.snapshot"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Calcola l'istantanea dai ``TableStatus``. Puro e sincrono: è la logica testabile.
    public static func snapshot(from statuses: [TableStatus], now: Date) -> SalaSnapshot {
        SalaSnapshot(freeTables: statuses.filter { !$0.occupied }.count,
                     totalTables: statuses.count,
                     updatedAt: now)
    }

    /// Deposita l'istantanea nell'App Group (best-effort).
    public static func write(_ snapshot: SalaSnapshot) {
        guard let defaults, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    /// Legge l'ultima istantanea pubblicata dall'app, se presente.
    public static func read() -> SalaSnapshot? {
        guard let defaults, let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SalaSnapshot.self, from: data)
    }
}
