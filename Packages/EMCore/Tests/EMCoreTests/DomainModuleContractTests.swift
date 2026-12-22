import Foundation
import Testing
@testable import EMCore
@testable import EMCoreDomain

private struct ScriptedOrders: OrdersBackend {
    let billResult: Result<OrderBill, EMCoreError>
    var mutationFailure: EMCoreError?

    func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill {
        try billResult.get()
    }

    func openOrder(tableId: UUID, covers: Int, waiterId: UUID?) async throws(EMCoreError) -> UUID {
        if let mutationFailure { throw mutationFailure }
        return try unavailable()
    }

    func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws(EMCoreError) -> [OrderLine] {
        try unavailable()
    }

    func order(id: UUID) async throws(EMCoreError) -> Order {
        try billResult.get().order
    }

    func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine] {
        try billResult.get().lines
    }

    func todayRevenueCents(timeZone: String) async throws(EMCoreError) -> Int {
        try unavailable()
    }

    func cancelOrder(_ orderId: UUID) async throws(EMCoreError) {
        try unavailableVoid()
    }

    func voidLine(_ lineId: UUID, quantity: Int, reason: String) async throws(EMCoreError) {
        try unavailableVoid()
    }

    func moveOrder(
        _ orderId: UUID, toTable tableId: UUID, merging: Bool
    ) async throws(EMCoreError) -> UUID {
        try unavailable()
    }

    func setPriceList(
        orderId: UUID,
        priceListId: UUID?,
        staffId: UUID?
    ) async throws(EMCoreError) {
        try unavailableVoid()
    }

    func setChannel(orderId: UUID, channel: OrderChannel) async throws(EMCoreError) -> UUID? {
        try unavailable()
    }

    func requestBill(orderId: UUID) async throws(EMCoreError) -> Date {
        try unavailable()
    }

    func fireCourse(orderId: UUID, course: Int) async throws(EMCoreError) -> [OrderLine] {
        try unavailable()
    }

    private func unavailable<T: Sendable>() throws(EMCoreError) -> T {
        throw .backend(BackendFailure(operation: "scripted.orders.unavailable"))
    }

    private func unavailableVoid() throws(EMCoreError) {
        throw .backend(BackendFailure(operation: "scripted.orders.unavailable"))
    }
}

@Test func ordersFacadeReturnsScriptedBill() async throws {
    let order = try EMJSON.decoder.decode(Order.self, from: Data("""
    {
      "id":"3fef3958-8d71-4712-ba2b-432c399a4966",
      "table_id":"1e40c092-d074-43c0-9474-5ad22126e0e6",
      "channel":"sala",
      "covers":4,
      "cover_charge_cents":200,
      "waiter_id":null,
      "price_list_id":null,
      "status":"aperto",
      "settled_customer_id":null,
      "opened_at":"2026-08-06T07:42:17+00:00",
      "closed_at":null,
      "discount_cents":0,
      "tip_cents":0
    }
    """.utf8))
    let expected = OrderBill(order: order, lines: [])
    let orders = Orders(backend: ScriptedOrders(billResult: .success(expected)))

    #expect(try await orders.bill(orderID: order.id) == expected)
}


/// Un errore del backend non cambia forma attraversando la facade: se cambiasse,
/// la feature dovrebbe indovinare cosa è successo dalla stringa.
@Test func backendFailuresStayTypedThroughTheFacade() async {
    let scripted = ScriptedOrders(billResult: .failure(
        .notFound(ResourceReference(kind: "order", id: "42"))
    ))
    let orders = Orders(backend: scripted)

    do {
        _ = try await orders.bill(orderID: UUID())
        Issue.record("la lettura doveva fallire")
    } catch {
        #expect(error == .notFound(ResourceReference(kind: "order", id: "42")))
    }
}

/// L'incertezza è l'unica informazione che la cassa non può ricostruire da sola:
/// se la facade la appiattisse, un ordine forse aperto verrebbe riaperto.
@Test func uncertainMutationOutcomeSurvivesTheFacade() async {
    let scripted = ScriptedOrders(
        billResult: .failure(.unauthenticated),
        mutationFailure: .connectivity(ConnectivityFailure(
            disposition: .mayHaveCommitted,
            diagnosticCode: "timeout"
        ))
    )
    let orders = Orders(backend: scripted)

    do {
        _ = try await orders.openOrder(tableId: UUID(), covers: 2, waiterId: nil)
        Issue.record("la mutazione doveva fallire")
    } catch .connectivity(let failure) {
        #expect(failure.disposition == .mayHaveCommitted)
        #expect(failure.diagnosticCode == "timeout")
    } catch {
        Issue.record("errore inatteso: \(error)")
    }
}
