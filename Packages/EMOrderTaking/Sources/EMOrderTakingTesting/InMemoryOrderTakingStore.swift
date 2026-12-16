public import Foundation
public import EMOrderTaking

/// Una presa comanda che tiene tutto in memoria.
///
/// È l'adapter deterministico del pacchetto, spedito invece che nascosto: chi
/// integra EMOrderTaking può provare il proprio flusso senza un database, e
/// senza riscrivere due protocolli a mano per farlo.
///
/// Registra ciò che riceve — ordini aperti, listini impostati — così un test
/// può chiedere non solo com'è finita, ma cosa è stato scritto.
public actor InMemoryOrderTakingStore {
    public private(set) var snapshotValue: OrderCatalogSnapshot
    /// Gli override di prezzo, per listino.
    public private(set) var overrides: [UUID: [UUID: Int]]
    /// Il listino restituito per un canale da `resolvePriceList(channel:)`.
    public private(set) var resolvedLists: [OrderChannel: UUID]

    /// I tavoli su cui è stato aperto un ordine, nell'ordine in cui è successo.
    public private(set) var openedTables: [(tableID: UUID, covers: Int, waiterID: UUID?)] = []
    /// I listini assegnati a un ordine.
    public private(set) var assignedLists: [(orderID: UUID, priceListID: UUID?)] = []
    /// I canali assegnati a un ordine.
    public private(set) var assignedChannels: [(orderID: UUID, channel: OrderChannel)] = []

    /// Quando è valorizzato, ogni operazione fallisce così.
    public var failure: OrderTakingDataFailure?

    private var ordersToLists: [UUID: UUID] = [:]

    public init(
        snapshot: OrderCatalogSnapshot = OrderCatalogSnapshot(
            categories: [], menuItems: [], departments: [],
            priceLists: [], comboGroups: [], comboOptions: []
        ),
        overrides: [UUID: [UUID: Int]] = [:],
        resolvedLists: [OrderChannel: UUID] = [:],
        failure: OrderTakingDataFailure? = nil
    ) {
        self.snapshotValue = snapshot
        self.overrides = overrides
        self.resolvedLists = resolvedLists
        self.failure = failure
    }

    /// Fa fallire ogni operazione successiva, per disegnare o guidare lo stato
    /// di errore senza staccare un cavo.
    public func fail(with failure: OrderTakingDataFailure?) {
        self.failure = failure
    }

    private func guardFailure() throws(OrderTakingDataFailure) {
        if let failure { throw failure }
    }

    /// Le due superfici, pronte da iniettare.
    public var stores: OrderTakingStores {
        OrderTakingStores(catalog: Catalogo(store: self), session: Sessione(store: self))
    }
}

extension InMemoryOrderTakingStore {
    /// La superficie di catalogo sopra lo store.
    public struct Catalogo: OrderCatalogData {
        let store: InMemoryOrderTakingStore

        public func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
            try await store.readSnapshot()
        }

        public func priceOverrides(
            listID: UUID
        ) async throws(OrderTakingDataFailure) -> [UUID: Int] {
            try await store.readOverrides(listID: listID)
        }
    }

    /// La superficie di sessione sopra lo store.
    public struct Sessione: OrderSessionData {
        let store: InMemoryOrderTakingStore

        public func orderPriceList(
            orderID: UUID
        ) async throws(OrderTakingDataFailure) -> UUID? {
            try await store.readOrderPriceList(orderID: orderID)
        }

        public func openOrder(
            tableID: UUID, covers: Int, waiterID: UUID?
        ) async throws(OrderTakingDataFailure) -> UUID {
            try await store.open(tableID: tableID, covers: covers, waiterID: waiterID)
        }

        public func setOrderPriceList(
            orderID: UUID, priceListID: UUID?, staffID: UUID?
        ) async throws(OrderTakingDataFailure) {
            try await store.assign(orderID: orderID, priceListID: priceListID)
        }

        public func resolvePriceList(
            channel: OrderChannel
        ) async throws(OrderTakingDataFailure) -> UUID? {
            try await store.resolve(channel: channel)
        }

        public func setOrderChannel(
            orderID: UUID, channel: OrderChannel
        ) async throws(OrderTakingDataFailure) -> UUID? {
            try await store.assign(orderID: orderID, channel: channel)
        }
    }

    func readSnapshot() throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        try guardFailure()
        return snapshotValue
    }

    func readOverrides(listID: UUID) throws(OrderTakingDataFailure) -> [UUID: Int] {
        try guardFailure()
        return overrides[listID] ?? [:]
    }

    func readOrderPriceList(orderID: UUID) throws(OrderTakingDataFailure) -> UUID? {
        try guardFailure()
        return ordersToLists[orderID]
    }

    func open(
        tableID: UUID, covers: Int, waiterID: UUID?
    ) throws(OrderTakingDataFailure) -> UUID {
        try guardFailure()
        openedTables.append((tableID, covers, waiterID))
        return UUID()
    }

    func assign(orderID: UUID, priceListID: UUID?) throws(OrderTakingDataFailure) {
        try guardFailure()
        assignedLists.append((orderID, priceListID))
        ordersToLists[orderID] = priceListID
    }

    func assign(orderID: UUID, channel: OrderChannel) throws(OrderTakingDataFailure) -> UUID? {
        try guardFailure()
        assignedChannels.append((orderID, channel))
        let listino = resolvedLists[channel]
        ordersToLists[orderID] = listino
        return listino
    }

    func resolve(channel: OrderChannel) throws(OrderTakingDataFailure) -> UUID? {
        try guardFailure()
        return resolvedLists[channel]
    }
}
