import Foundation
import Testing
@testable import EMCore

@Suite(.enabled(if: integrationEnabled))
struct DeviceRepositoryIntegrationTests {
    func loggedClient() async throws -> SupabaseClient {
        let client = SupabaseConfig.makeClient()
        _ = try await client.auth.signIn(email: "admin@dev.local", password: "dev-password")
        return client
    }

    @Test func loadsSeededDevices() async throws {
        let repo = DeviceRepository(client: try await loggedClient())
        let devices = try await repo.devices()
        #expect(devices.count == 4)
        #expect(devices.contains { $0.department == "cucina" && $0.driver == "epson_epos" })
        #expect(devices.filter { $0.kind == "fiscal_register" }.count == 1)
    }

    @Test func onlyActiveDevicesAreReturned() async throws {
        let repo = DeviceRepository(client: try await loggedClient())
        #expect(try await repo.devices().allSatisfy(\.active))
    }
}
