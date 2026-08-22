public import Foundation
public import EMCore

/// Stable failures exposed by OrderTaking's persistence seams.
///
/// Database adapters translate their own transport errors here. This keeps the
/// feature independent from a particular SDK without inventing a generic
/// database abstraction.
public enum OrderTakingDataFailure: LocalizedError, Sendable, Equatable {
    case unavailable
    case mutationMayHaveCommitted
    case unauthorized
    case invalidResponse
    case rejected(code: String)

    public var diagnosticCode: String {
        switch self {
        case .unavailable: "unavailable"
        case .mutationMayHaveCommitted: "mutation-may-have-committed"
        case .unauthorized: "unauthorized"
        case .invalidResponse: "invalid-response"
        case .rejected(let code): code
        }
    }

    public var errorDescription: String? { diagnosticCode }
}

/// The complete catalog needed to start an order-taking flow.
public struct OrderCatalogSnapshot: Sendable, Equatable {
    public let categories: [MenuCategory]
    public let items: [MenuItem]
    public let devices: [DeviceConfiguration]
    public let priceLists: [PriceList]
    public let comboGroups: [ComboGroup]
    public let comboOptions: [ComboOption]

    public init(
        categories: [MenuCategory],
        items: [MenuItem],
        devices: [DeviceConfiguration],
        priceLists: [PriceList],
        comboGroups: [ComboGroup],
        comboOptions: [ComboOption]
    ) {
        self.categories = categories
        self.items = items
        self.devices = devices
        self.priceLists = priceLists
        self.comboGroups = comboGroups
        self.comboOptions = comboOptions
    }
}

/// Read-only catalog operations owned by OrderTaking.
public protocol OrderCatalogData: Sendable {
    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot
    func priceOverrides(
        listID: UUID
    ) async throws(OrderTakingDataFailure) -> [UUID: Int]
}

/// Open-order and price-list operations owned by OrderTaking.
public protocol OrderSessionData: Sendable {
    func orderPriceList(
        orderID: UUID
    ) async throws(OrderTakingDataFailure) -> UUID?
    func openOrder(
        tableID: UUID,
        covers: Int,
        waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID
    func setOrderPriceList(
        orderID: UUID,
        priceListID: UUID?,
        staffID: UUID?
    ) async throws(OrderTakingDataFailure)
    func resolvePriceList(
        channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID?
}

/// EMCore adapter for the feature-owned catalog seam.
public struct EMCoreOrderCatalogData: OrderCatalogData {
    private let menu: MenuCatalog
    private let devices: Devices

    public init(client: EMCoreClient) {
        menu = client.menu
        devices = client.devices
    }

    public init(menu: MenuCatalog, devices: Devices) {
        self.menu = menu
        self.devices = devices
    }

    public func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        do {
            async let categories = menu.categories()
            async let items = menu.items()
            async let devices = devices.devices()
            async let priceLists = menu.priceLists()
            async let comboGroups = menu.comboGroups()
            async let comboOptions = menu.comboOptions()
            return try await OrderCatalogSnapshot(
                categories: categories,
                items: items,
                devices: devices,
                priceLists: priceLists,
                comboGroups: comboGroups,
                comboOptions: comboOptions
            )
        } catch {
            throw Self.translate(error)
        }
    }

    public func priceOverrides(
        listID: UUID
    ) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        do {
            return try await menu.priceOverrides(listId: listID)
        } catch {
            throw Self.translate(error)
        }
    }

    private static func translate(_ error: any Error) -> OrderTakingDataFailure {
        guard let failure = error as? EMCoreError else { return .invalidResponse }
        return failure.orderTakingDataFailure
    }
}

/// EMCore adapter for the feature-owned order-session seam.
public struct EMCoreOrderSessionData: OrderSessionData {
    private let orders: Orders
    private let menu: MenuCatalog

    public init(client: EMCoreClient) {
        orders = client.orders
        menu = client.menu
    }

    public init(orders: Orders, menu: MenuCatalog) {
        self.orders = orders
        self.menu = menu
    }

    public func orderPriceList(
        orderID: UUID
    ) async throws(OrderTakingDataFailure) -> UUID? {
        do {
            return try await orders.order(id: orderID).priceListId
        } catch {
            throw error.orderTakingDataFailure
        }
    }

    public func openOrder(
        tableID: UUID,
        covers: Int,
        waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID {
        do {
            return try await orders.openOrder(
                tableId: tableID,
                covers: covers,
                waiterId: waiterID
            )
        } catch {
            throw error.orderTakingDataFailure
        }
    }

    public func setOrderPriceList(
        orderID: UUID,
        priceListID: UUID?,
        staffID: UUID?
    ) async throws(OrderTakingDataFailure) {
        do {
            try await orders.setPriceList(
                orderId: orderID,
                priceListId: priceListID,
                staffId: staffID
            )
        } catch {
            throw error.orderTakingDataFailure
        }
    }

    public func resolvePriceList(
        channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? {
        do {
            return try await menu.resolvePriceList(channel: channel)
        } catch {
            throw error.orderTakingDataFailure
        }
    }
}

extension EMCoreError {
    var orderTakingDataFailure: OrderTakingDataFailure {
        switch self {
        case .cancelled(.mayHaveCommitted):
            .mutationMayHaveCommitted
        case .connectivity(let detail) where detail.disposition == .mayHaveCommitted:
            .mutationMayHaveCommitted
        case .configuration, .cancelled(.notSent), .connectivity, .backend:
            .unavailable
        case .unauthenticated, .forbidden:
            .unauthorized
        case .invalidResponse:
            .invalidResponse
        case .validation(let detail):
            .rejected(code: detail.diagnosticCode)
        case .conflict(let detail):
            .rejected(code: detail.diagnosticCode)
        case .notFound:
            .rejected(code: "not-found")
        }
    }
}
