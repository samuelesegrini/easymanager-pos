import Foundation
import Supabase

/// Riga della tabella `devices`. Sta in EMCore e non in EMHardwareKit:
/// quel package non deve sapere che esiste un database.
public struct DeviceRow: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let kind: String
    public let driver: String
    public let host: String
    public let department: String?
    public let active: Bool
}

public struct DeviceRepository: Sendable {
    let client: SupabaseClient
    public init(client: SupabaseClient) { self.client = client }

    public func devices() async throws -> [DeviceRow] {
        try await client.from("devices").select()
            .eq("active", value: true)
            .order("name").execute().value
    }
}
