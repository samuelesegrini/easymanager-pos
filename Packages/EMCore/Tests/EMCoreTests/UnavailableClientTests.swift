import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

/// Il client «non raggiungibile» è l'adapter deterministico che ogni facade
/// pubblica attraversa: verifica in un posto solo che le dodici facciate
/// parlino davvero con il proprio backend e che l'errore resti tipizzato.
@Suite("EMCoreClient.unavailable")
struct UnavailableClientTests {
    private let expected = EMCoreError.connectivity(ConnectivityFailure(
        disposition: .notSent,
        diagnosticCode: "unavailable"
    ))

    @Test("Costruirlo non chiede configurazione e non apre connessioni")
    func composesWithoutConfiguration() {
        _ = EMCoreClient.unavailable
    }

    @Test("Ogni lettura di dominio riporta lo stesso errore tipizzato")
    func everyDomainReadReportsTypedUnavailability() async {
        let client = EMCoreClient.unavailable

        await expectUnavailable { _ = try await client.menu.orderingCatalog() }
        await expectUnavailable { _ = try await client.menu.categories() }
        await expectUnavailable { _ = try await client.orders.bill(orderID: UUID()) }
        await expectUnavailable { _ = try await client.tables.tableStatus() }
        await expectUnavailable { _ = try await client.checkout.payments(orderId: UUID()) }
        await expectUnavailable { _ = try await client.loyalty.overview() }
        await expectUnavailable { _ = try await client.inventory.overview() }
        await expectUnavailable { _ = try await client.workforce.allStaff() }
        await expectUnavailable { _ = try await client.workforce.actionLog(from: Date(), to: Date()) }
        await expectUnavailable { try await client.station.endShift() }
        await expectUnavailable { _ = try await client.devices.devices() }
        await expectUnavailable { _ = try await client.integrations.recentEvents() }
        await expectUnavailable { _ = try await client.reservations.agenda(day: Date()) }
        await expectUnavailable { _ = try await client.reports.day() }
        await expectUnavailable { _ = try await client.integrations.itemsToMap() }
        await expectUnavailable { _ = try await client.integrations.retry(eventId: UUID()) }
        await expectUnavailable { _ = try await client.reservations.capacity() }
        await expectUnavailable { _ = try await client.reservations.stays() }
        await expectUnavailable { _ = try await client.reservations.waitlist() }
        await expectUnavailable { _ = try await client.reservations.serviceSheet(from: Date(), to: Date()) }
        await expectUnavailable { _ = try await client.reservations.guests(orderId: UUID()) }
        await expectUnavailable { _ = try await client.loyalty.card(customerId: UUID()) }
        await expectUnavailable { try await client.tables.markClean(tableId: UUID()) }
        await expectUnavailable {
            try await client.orders.voidLine(UUID(), quantity: 1, reason: "x")
        }
        await expectUnavailable {
            _ = try await client.orders.moveOrder(UUID(), toTable: UUID(), merging: false)
        }
        await expectUnavailable { _ = try await client.orders.setChannel(orderId: UUID(), channel: .asporto) }
        await expectUnavailable { _ = try await client.reports.period(from: Date(), through: Date()) }
        await expectUnavailable { _ = try await client.reports.vat(from: Date(), through: Date()) }
        await expectUnavailable { _ = try await client.orders.requestBill(orderId: UUID()) }
        await expectUnavailable { _ = try await client.checkout.openPosAttempt(orderId: UUID()) }
        await expectUnavailable {
            _ = try await client.checkout.unfiscalizedOrders(from: Date(), to: Date())
        }
        await expectUnavailable { _ = try await client.cashRegister.totals() }
        await expectUnavailable { _ = try await client.venue.settings() }
        await expectUnavailable { _ = try await client.station.restore() }
        await expectUnavailable { _ = try await client.kitchen.activeLines(department: "cucina") }
    }

    /// Una mutazione non partita non è un esito incerto: se lo fosse, ogni
    /// preview aperta a freddo chiederebbe una riconciliazione che non serve.
    @Test("Una mutazione irraggiungibile risulta non inviata, non incerta")
    func mutationsReportNotSentRatherThanUncertainty() async {
        let client = EMCoreClient.unavailable

        await expectUnavailable {
            _ = try await client.orders.openOrder(tableId: UUID(), covers: 2, waiterId: nil)
        }
        await expectUnavailable {
            try await client.kitchen.advance(UUID(), to: .pronta)
        }

        do {
            try await client.menu.setSoldOut(itemId: UUID(), true)
            Issue.record("la mutazione doveva fallire")
        } catch {
            #expect(error.mutationDisposition == .notSent)
        }
    }

    @Test("Le osservazioni emettono un solo aggiornamento stale e finiscono")
    func observationsEmitOneStaleUpdateAndFinish() async {
        var floor: [ResourceUpdate<TableSnapshot, EMCoreError>] = []
        for await update in EMCoreClient.unavailable.tables.floorUpdates() {
            floor.append(update)
        }
        #expect(floor == [.stale(nil, expected)])

        var kitchen: [ResourceUpdate<[KitchenLine], EMCoreError>] = []
        for await update in EMCoreClient.unavailable.kitchen.lineUpdates(department: "cucina") {
            kitchen.append(update)
        }
        #expect(kitchen == [.stale(nil, expected)])
    }

    private func expectUnavailable(
        _ operation: () async throws -> Void,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        do {
            try await operation()
            Issue.record("l'operazione doveva fallire", sourceLocation: sourceLocation)
        } catch let failure as EMCoreError {
            #expect(failure == expected, sourceLocation: sourceLocation)
        } catch {
            Issue.record("errore non tipizzato: \(error)", sourceLocation: sourceLocation)
        }
    }
}

private extension EMCoreError {
    var mutationDisposition: MutationDisposition {
        switch self {
        case .cancelled(let disposition): disposition
        case .connectivity(let failure): failure.disposition
        default: .notSent
        }
    }
}
