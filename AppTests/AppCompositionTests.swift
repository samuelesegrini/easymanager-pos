import Foundation
import Testing
import EMCore
import EMOrderTaking
@testable import EasyManager

private struct ScriptedStationSession: AppSession {
    func restore() async throws -> Station { .previewCassa }

    func configure(_ credentials: StationCredentials) async throws -> Station {
        .previewCassa
    }

    func verifyPIN(staffID: UUID, pin: String) async throws -> Bool { true }

    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws {}
}

@MainActor
@Test func appModelNeedsSessionAndDeliveryRatherThanACompleteClient() {
    let model = AppModel(
        session: ScriptedStationSession(),
        orderDelivery: .preview,
        data: .preview
    )

    #expect(model.phase == .loading)
}
