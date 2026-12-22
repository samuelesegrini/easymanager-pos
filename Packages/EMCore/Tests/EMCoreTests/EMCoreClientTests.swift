import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

@Suite("EMCoreClient")
struct EMCoreClientTests {
    @Test("Live construction rejects an empty public key")
    func rejectsEmptyPublicKey() {
        let configuration = EMCoreConfiguration(
            endpoint: URL(string: "https://example.invalid")!,
            publicKey: "",
            sessionPersistence: .memory
        )

        #expect(throws: EMCoreError.configuration(.missingPublicKey)) {
            _ = try EMCoreClient.live(configuration: configuration)
        }
    }

    @Test("Live construction rejects a non-HTTP endpoint")
    func rejectsUnsupportedEndpoint() {
        let configuration = EMCoreConfiguration(
            endpoint: URL(filePath: "/tmp/emcore"),
            publicKey: "public-key",
            sessionPersistence: .memory
        )

        #expect(throws: EMCoreError.configuration(.unsupportedEndpointScheme)) {
            _ = try EMCoreClient.live(configuration: configuration)
        }
    }

    @Test("One live client composes every domain module")
    func composesDomainModules() throws {
        let client = try EMCoreClient.live(
            configuration: EMCoreConfiguration(
                endpoint: URL(string: "http://127.0.0.1:54321")!,
                publicKey: "public-key",
                sessionPersistence: .memory
            )
        )

        _ = client.orders
        _ = client.menu
        _ = client.tables
        _ = client.kitchen
        _ = client.checkout
        _ = client.loyalty
        _ = client.inventory
        _ = client.workforce
        _ = client.station
        _ = client.devices
        _ = client.integrations
        _ = client.reservations
        _ = client.reports
        _ = client.cashRegister
        _ = client.venue
    }
}
