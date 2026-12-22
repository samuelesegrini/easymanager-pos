public import EMEssentials
public import Foundation

/// Stable failures exposed by Order Taking's persistence seams.
public enum OrderTakingDataFailure: Error, Sendable, Equatable {
    case unavailable
    case mutationMayHaveCommitted
    case unauthorized
    case invalidResponse
    case rejected(code: String)

    public var mutationDisposition: MutationDisposition {
        self == .mutationMayHaveCommitted ? .mayHaveCommitted : .notSent
    }

    public var diagnosticCode: String {
        switch self {
        case .unavailable: "unavailable"
        case .mutationMayHaveCommitted: "mutation-may-have-committed"
        case .unauthorized: "unauthorized"
        case .invalidResponse: "invalid-response"
        case .rejected(let code): code
        }
    }
}

/// The complete catalog required to start an order-taking flow.
public struct OrderCatalogSnapshot: Sendable, Equatable {
    public let categories: [MenuCategory]
    public let menuItems: [MenuItem]
    public let departments: [String]
    public let priceLists: [PriceList]
    public let comboGroups: [ComboGroup]
    public let comboOptions: [ComboOption]

    public var items: [MenuItem] { menuItems }

    public init(
        categories: [MenuCategory] = [],
        menuItems: [MenuItem],
        departments: [String],
        priceLists: [PriceList],
        comboGroups: [ComboGroup] = [],
        comboOptions: [ComboOption] = []
    ) {
        self.categories = categories
        self.menuItems = menuItems
        self.departments = departments
        self.priceLists = priceLists
        self.comboGroups = comboGroups
        self.comboOptions = comboOptions
    }
}

/// Read-only catalog operations owned by Order Taking.
public protocol OrderCatalogData: Sendable {
    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot
    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int]
}

/// Open-order and frozen-price-list operations owned by Order Taking.
public protocol OrderSessionData: Sendable {
    func orderPriceList(orderID: UUID) async throws(OrderTakingDataFailure) -> UUID?
    func openOrder(
        tableID: UUID, covers: Int, waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID
    func setOrderPriceList(
        orderID: UUID, priceListID: UUID?, staffID: UUID?
    ) async throws(OrderTakingDataFailure)
    func resolvePriceList(channel: OrderChannel) async throws(OrderTakingDataFailure) -> UUID?
    /// Changes the channel of an open, still empty order (take-away at the
    /// counter) and returns the price list that now applies to it.
    ///
    /// Lines freeze their price when they are added, so a backend should refuse
    /// the change once the order has lines.
    func setOrderChannel(
        orderID: UUID, channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID?
}

public extension OrderSessionData {
    /// Backends written before 0.3.0 do not know channels: the change is
    /// refused, and the order stays on the dining-room channel.
    func setOrderChannel(
        orderID: UUID, channel: OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? {
        throw .rejected(code: "unsupported")
    }
}

/// The coherent persistence surface required by an ordering session.
public struct OrderTakingStores: Sendable {
    public let catalog: any OrderCatalogData
    public let session: any OrderSessionData

    public init(catalog: any OrderCatalogData, session: any OrderSessionData) {
        self.catalog = catalog
        self.session = session
    }
}
