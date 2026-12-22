import Foundation
import Testing
import EMCore
@testable import EMCoreDomain

@Test("A consumer composes EMCore without importing its live vendor")
func composesWithoutVendorDependency() throws {
    let configuration = EMCoreConfiguration(
        endpoint: try #require(URL(string: "https://example.invalid")),
        publicKey: "public-key",
        sessionPersistence: .memory
    )

    let client = try EMCoreClient.live(configuration: configuration)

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
}
