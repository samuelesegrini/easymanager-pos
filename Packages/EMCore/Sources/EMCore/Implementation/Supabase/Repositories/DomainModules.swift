internal import EMCoreDomain
internal import Foundation
internal import Supabase

/// Kitchen-display operations composed from the shared live client.
struct SupabaseKitchen: KitchenBackend {
    let client: SupabaseClient
    /// L'adapter degli ordini, non la sua facade pubblica: la cucina legge e
    /// muove righe d'ordine, e quelle due operazioni non sono di nessuno
    /// all'infuori di qui.
    let orders: SupabaseOrders

    init(client: SupabaseClient) {
        self.client = client
        orders = SupabaseOrders(client: client)
    }

    /// Authoritative department snapshots followed by typed freshness updates.
    func lineUpdates(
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

    func activeLines(
        department: String
    ) async throws(EMCoreError) -> [KitchenLine] {
        try await SupabaseFailureTranslation.read(client: client, operation: "kitchen.activeLines") {
            try await orders.activeKitchenLines(department: department)
        }
    }

    func advance(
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

    func revert(
        _ lineID: UUID,
        from current: OrderLineStatus,
        to previous: OrderLineStatus
    ) async throws(EMCoreError) -> Bool {
        try await orders.revertLine(lineID, from: current, to: previous)
    }
}

/// Authentication, station lookup, and PIN verification for one host session.
struct SupabaseStationSession: StationSessionBackend {
    let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func restore() async throws(EMCoreError) -> Station {
        try await SupabaseFailureTranslation.read(client: client, operation: "station.restore") {
            _ = try await client.auth.session
            return try await StationSettings(client: client).myStation()
        }
    }

    func configure(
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

    func verifyPIN(
        staffID: UUID,
        pin: String
    ) async throws(EMCoreError) -> Bool {
        try await SupabaseFailureTranslation.read(client: client, operation: "station.verifyPIN") {
            try await PinService(client: client).verify(staffId: staffID, pin: pin)
        }
    }

    func minimumAppVersion() async throws(EMCoreError) -> AppVersion {
        struct Requirement: Decodable { let minimumVersion: String }
        let requirement: Requirement = try await SupabaseFailureTranslation.read(
            client: client, operation: "station.minimumAppVersion"
        ) {
            try await client.query("app_requirements").select("minimum_version")
                .single().execute().value
        }
        guard let version = AppVersion(requirement.minimumVersion) else {
            throw .invalidResponse(ResponseFailure(diagnosticCode: "app-version"))
        }
        return version
    }

    func endShift() async throws(EMCoreError) {
        try await SupabaseFailureTranslation.call(
            operation: "station.endShift",
            disposition: .mayHaveCommitted
        ) {
            _ = try await client.rpc("end_staff_session").execute()
        }
    }

    func updateFeedback(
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

extension Kitchen {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseKitchen(client: client))
    }
}

extension StationSession {
    init(client: SupabaseClient) {
        self.init(backend: SupabaseStationSession(client: client))
    }
}
