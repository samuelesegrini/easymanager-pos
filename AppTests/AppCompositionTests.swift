import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMOrderTaking
@testable import EasyManager

private struct ScriptedStationSession: AppSession {
    func restore() async throws(AdminDataFailure) -> Station { .previewCassa }

    func configure(
        _ credentials: StationCredentials
    ) async throws(AdminDataFailure) -> Station {
        .previewCassa
    }

    func verifyPIN(staffID: UUID, pin: String) async throws(AdminDataFailure) -> Bool { true }

    func endShift() async throws(AdminDataFailure) {}

    func minimumAppVersion() async throws(AdminDataFailure) -> AppVersion {
        AppVersion(major: 0, minor: 7, patch: 0)
    }

    func updateFeedback(
        soundEnabled: Bool,
        hapticsEnabled: Bool,
        volume: Int
    ) async throws(AdminDataFailure) {}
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
