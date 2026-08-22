public import Foundation
internal import Supabase

/// Kitchen-display operations composed from the shared live client.
public struct Kitchen: Sendable {
    let client: SupabaseClient
    let orders: Orders

    init(client: SupabaseClient) {
        self.client = client
        orders = Orders(client: client)
    }

    /// Authoritative department snapshots followed by typed freshness updates.
    public func lineUpdates(
        department: String
    ) -> AsyncStream<ResourceUpdate<[KitchenLine], EMCoreError>> {
        SupabaseSnapshotObservation.updates(
            client: client,
            tables: ["orders", "order_lines"]
        ) {
            () async throws(EMCoreError) -> [KitchenLine] in
            try await self.activeLines(department: department)
        }
    }

    public func activeLines(
        department: String
    ) async throws(EMCoreError) -> [KitchenLine] {
        try await SupabaseFailureTranslation.read(client: client, operation: "kitchen.activeLines") {
            try await orders.activeKitchenLines(department: department)
        }
    }

    public func advance(
        _ lineID: UUID,
        to status: OrderLineStatus
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "kitchen.advance",
            disposition: .mayHaveCommitted
        ) {
            try await orders.advanceLine(lineID, to: status)
        }
    }
}

public struct StationCredentials: Sendable, Equatable {
    public let email: String
    public let password: String

    public init(email: String, password: String) {
        self.email = email
        self.password = password
    }
}

/// Authentication, station lookup, and PIN verification for one host session.
public struct StationSession: Sendable {
    let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    public func restore() async throws(EMCoreError) -> Station {
        try await SupabaseFailureTranslation.read(client: client, operation: "station.restore") {
            _ = try await client.auth.session
            return try await StationSettings(client: client).myStation()
        }
    }

    public func configure(
        _ credentials: StationCredentials
    ) async throws(EMCoreError) -> Station {
        try await SupabaseFailureTranslation.call(
            operation: "station.configure",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.auth.signIn(
                email: credentials.email,
                password: credentials.password
            )
            return try await StationSettings(client: client).myStation()
        }
    }

    public func verifyPIN(
        staffID: UUID,
        pin: String
    ) async throws(EMCoreError) -> Bool {
        try await SupabaseFailureTranslation.read(client: client, operation: "station.verifyPIN") {
            try await PinService(client: client).verify(staffId: staffID, pin: pin)
        }
    }

    public func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "station.updateFeedback",
            disposition: .mayHaveCommitted
        ) {
            try await StationSettings(client: client).setMyFeedback(
                soundEnabled: soundEnabled,
                hapticsEnabled: hapticsEnabled,
                volume: volume
            )
        }
    }
}
