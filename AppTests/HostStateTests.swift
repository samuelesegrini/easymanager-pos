import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

@MainActor @Test func pinCodeIsPublishedOnlyAtItsFixedLength() {
    let model = PinPadModel()
    for digit in [1, 2, 3] { model.tap(digit) }
    #expect(model.code == nil)
    model.tap(4)
    model.tap(5)
    #expect(model.code == "1234")
}

@Test func salaSnapshotCountsFreeTables() {
    func table(occupied: Bool) -> TableStatus {
        TableStatus(
            tableId: UUID(), roomId: UUID(), name: "T", seats: 2,
            posX: 0, posY: 0, shape: "square",
            orderId: occupied ? UUID() : nil,
            covers: occupied ? 2 : nil,
            openedAt: nil,
            occupied: occupied
        )
    }
    let now = Date(timeIntervalSince1970: 1_000)

    let snapshot = SalaSnapshotStore.snapshot(
        from: [table(occupied: false), table(occupied: true)],
        now: now
    )

    #expect(snapshot.freeTables == 1)
    #expect(snapshot.totalTables == 2)
    #expect(snapshot.updatedAt == now)
}

@Test func hostConfigurationPrefersEnvironmentOverBundle() {
    let configuration = EMCoreHostConfiguration.resolve(
        environment: [
            "EM_SUPABASE_URL": "https://environment.example",
            "EM_SUPABASE_ANON_KEY": "environment-key",
            "EM_IT": "1",
        ],
        bundleValues: [
            "EMSupabaseURL": "https://bundle.example",
            "EMSupabaseAnonKey": "bundle-key",
        ]
    )

    #expect(configuration.endpoint.absoluteString == "https://environment.example")
    #expect(configuration.publicKey == "environment-key")
    #expect(configuration.sessionPersistence == .memory)
}

@Test func hostConfigurationIgnoresBuildSettingPlaceholders() {
    let configuration = EMCoreHostConfiguration.resolve(
        environment: [:],
        bundleValues: [
            "EMSupabaseURL": "$(EM_SUPABASE_URL)",
            "EMSupabaseAnonKey": "",
        ]
    )

    #expect(configuration.endpoint.absoluteString == "http://127.0.0.1:54321")
}
