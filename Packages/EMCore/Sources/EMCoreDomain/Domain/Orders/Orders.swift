public import Foundation

/// An order and its frozen, authoritative lines as one coherent checkout read.
public struct OrderBill: Sendable, Equatable {
    public let order: Order
    public let lines: [OrderLine]

    public init(order: Order, lines: [OrderLine]) {
        self.order = order
        self.lines = lines
    }
}

package protocol OrdersBackend: Sendable {
    func openOrder(
        tableId: UUID,
        covers: Int,
        waiterId: UUID?
    ) async throws(EMCoreError) -> UUID
    func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws(EMCoreError) -> [OrderLine]
    func order(id: UUID) async throws(EMCoreError) -> Order
    func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine]
    func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill
    func todayRevenueCents(timeZone: String) async throws(EMCoreError) -> Int
    func cancelOrder(_ orderId: UUID) async throws(EMCoreError)
    func voidLine(_ lineId: UUID, quantity: Int, reason: String) async throws(EMCoreError)
    func moveOrder(
        _ orderId: UUID, toTable tableId: UUID, merging: Bool
    ) async throws(EMCoreError) -> UUID
    func setPriceList(
        orderId: UUID,
        priceListId: UUID?,
        staffId: UUID?
    ) async throws(EMCoreError)
    func setChannel(orderId: UUID, channel: OrderChannel) async throws(EMCoreError) -> UUID?
    func requestBill(orderId: UUID) async throws(EMCoreError) -> Date
    func fireCourse(orderId: UUID, course: Int) async throws(EMCoreError) -> [OrderLine]
}

/// Order lifecycle and coherent order reads.
///
/// The facade is vendor-neutral. EMCore's live factory supplies its internal
/// adapter; feature packages expose smaller interfaces for alternate stores.
public struct Orders: Sendable {
    private let backend: any OrdersBackend

    package init(backend: any OrdersBackend) {
        self.backend = backend
    }

    public func openOrder(
        tableId: UUID,
        covers: Int,
        waiterId: UUID?
    ) async throws(EMCoreError) -> UUID {
        try await backend.openOrder(
            tableId: tableId,
            covers: covers,
            waiterId: waiterId
        )
    }

    public func submitOrder(
        submissionId: UUID,
        tableId: UUID,
        covers: Int,
        waiterId: UUID?,
        lines: [NewOrderLine]
    ) async throws(EMCoreError) -> [OrderLine] {
        try await backend.submitOrder(
            submissionId: submissionId,
            tableId: tableId,
            covers: covers,
            waiterId: waiterId,
            lines: lines
        )
    }

    public func order(id: UUID) async throws(EMCoreError) -> Order {
        try await backend.order(id: id)
    }

    public func lines(orderId: UUID) async throws(EMCoreError) -> [OrderLine] {
        try await backend.lines(orderId: orderId)
    }

    /// Reads the order and its frozen lines as one coherent bill input.
    public func bill(orderID: UUID) async throws(EMCoreError) -> OrderBill {
        try await backend.bill(orderID: orderID)
    }

    public func todayRevenueCents(
        timeZone: String = "Europe/Rome"
    ) async throws(EMCoreError) -> Int {
        try await backend.todayRevenueCents(timeZone: timeZone)
    }

    public func cancelOrder(_ orderId: UUID) async throws(EMCoreError) {
        try await backend.cancelOrder(orderId)
    }

    /// Storna una riga già inviata, tutta o in parte (migrazione `00039`).
    /// Chiede il permesso `annulla_conto` alla persona del turno.
    public func voidLine(
        _ lineId: UUID, quantity: Int, reason: String
    ) async throws(EMCoreError) {
        try await backend.voidLine(lineId, quantity: quantity, reason: reason)
    }

    /// Sposta un conto su un tavolo libero, o lo unisce a quello del tavolo
    /// d'arrivo.
    /// - Parameter merging: Quello che si è mostrato alla persona. Se il tavolo
    ///   nel frattempo è cambiato il server rifiuta, invece di unire due conti
    ///   per sorpresa.
    /// - Returns: Il conto che resta aperto.
    @discardableResult
    public func moveOrder(
        _ orderId: UUID, toTable tableId: UUID, merging: Bool
    ) async throws(EMCoreError) -> UUID {
        try await backend.moveOrder(orderId, toTable: tableId, merging: merging)
    }

    public func setPriceList(
        orderId: UUID,
        priceListId: UUID?,
        staffId: UUID?
    ) async throws(EMCoreError) {
        try await backend.setPriceList(
            orderId: orderId,
            priceListId: priceListId,
            staffId: staffId
        )
    }

    /// Cambia il canale di un conto appena aperto e ancora vuoto
    /// (`set_order_channel`, migrazione `00037`): è l'asporto preso al banco.
    ///
    /// Il server risolve il listino del canale nuovo e lo restituisce, così chi
    /// chiama riprezza il menù senza un secondo giro; l'asporto non ha coperto.
    /// Rifiuta (`23514`) un conto che ha già righe e il canale `delivery`.
    @discardableResult
    public func setChannel(orderId: UUID, channel: OrderChannel) async throws(EMCoreError) -> UUID? {
        try await backend.setChannel(orderId: orderId, channel: channel)
    }

    /// Segna che il tavolo ha chiesto il conto (`request_bill`, `00042`).
    ///
    /// Non serve il permesso di cassa: portare il preconto al tavolo è lavoro di
    /// sala. Se il tavolo ordina ancora il segno sparisce da solo.
    @discardableResult
    public func requestBill(orderId: UUID) async throws(EMCoreError) -> Date {
        try await backend.requestBill(orderId: orderId)
    }

    /// Chiama una portata: «via i secondi» (`fire_course`, `00046`).
    ///
    /// Fa partire anche le portate precedenti, se qualcuna aspettava ancora.
    /// - Returns: Le righe partite con questa chiamata; vuoto se la portata era
    ///   già stata chiamata da un'altra postazione.
    @discardableResult
    public func fireCourse(orderId: UUID, course: Int) async throws(EMCoreError) -> [OrderLine] {
        try await backend.fireCourse(orderId: orderId, course: course)
    }
}
