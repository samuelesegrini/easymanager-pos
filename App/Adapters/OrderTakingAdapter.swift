import Foundation
import EMCoreDomain
import EMOrderTaking

extension OrderTakingStores {
    /// Il catalogo e la sessione d'ordine sopra EMCore.
    static func emCore(menu: MenuCatalog, orders: Orders) -> OrderTakingStores {
        OrderTakingStores(
            catalog: EMCoreOrderCatalogData(menu: menu),
            session: EMCoreOrderSessionData(orders: orders, menu: menu)
        )
    }
}

/// Il menu di EMCore visto dalla presa comande.
struct EMCoreOrderCatalogData: OrderCatalogData {
    let menu: MenuCatalog

    func snapshot() async throws(OrderTakingDataFailure) -> OrderCatalogSnapshot {
        do {
            return OrderCatalogSnapshot(try await menu.orderingCatalog())
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }

    func priceOverrides(listID: UUID) async throws(OrderTakingDataFailure) -> [UUID: Int] {
        do {
            return try await menu.priceOverrides(listId: listID)
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }
}

/// Gli ordini di EMCore visti dalla presa comande.
struct EMCoreOrderSessionData: OrderSessionData {
    let orders: Orders
    let menu: MenuCatalog

    func orderPriceList(orderID: UUID) async throws(OrderTakingDataFailure) -> UUID? {
        do {
            return try await orders.order(id: orderID).priceListId
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }

    func openOrder(
        tableID: UUID, covers: Int, waiterID: UUID?
    ) async throws(OrderTakingDataFailure) -> UUID {
        do {
            return try await orders.openOrder(tableId: tableID, covers: covers, waiterId: waiterID)
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }

    func setOrderPriceList(
        orderID: UUID, priceListID: UUID?, staffID: UUID?
    ) async throws(OrderTakingDataFailure) {
        do {
            try await orders.setPriceList(orderId: orderID, priceListId: priceListID, staffId: staffID)
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }

    func resolvePriceList(
        channel: EMOrderTaking.OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? {
        do {
            return try await menu.resolvePriceList(channel: EMCoreDomain.OrderChannel(channel))
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }

    func setOrderChannel(
        orderID: UUID, channel: EMOrderTaking.OrderChannel
    ) async throws(OrderTakingDataFailure) -> UUID? {
        do {
            return try await orders.setChannel(orderId: orderID,
                                               channel: EMCoreDomain.OrderChannel(channel))
        } catch {
            throw OrderTakingDataFailure(error)
        }
    }
}

/// Il trasporto della coda comande: consegna a EMCore un invio idempotente.
struct EMCoreOrderTransport: OrderSubmissionTransport {
    let orders: Orders

    func submit(
        _ intent: OrderSubmissionIntent
    ) async throws(OrderTransportFailure) -> OrderSubmissionReceipt {
        let lines: [EMCoreDomain.OrderLine]
        do {
            lines = try await orders.submitOrder(
                submissionId: intent.id,
                tableId: intent.tableID,
                covers: intent.covers,
                waiterId: intent.waiterID,
                lines: intent.lines.map(EMCoreDomain.NewOrderLine.init)
            )
        } catch {
            throw OrderTransportFailure(error)
        }
        guard let orderID = lines.first?.orderId else {
            throw .rejected(OrderRejection(code: "empty-response"))
        }
        return OrderSubmissionReceipt(orderID: orderID, lines: lines.map(EMOrderTaking.OrderLine.init))
    }
}

extension OrderCatalogSnapshot {
    /// I reparti sono quelli delle stampanti attive che ne dichiarano uno: e'
    /// la stessa lista che la presa comande usava quando leggeva i dispositivi.
    init(_ catalog: OrderingCatalog) {
        let departments = catalog.devices
            .filter(\.active)
            .compactMap(\.department)
        self.init(
            categories: catalog.categories.map(EMOrderTaking.MenuCategory.init),
            menuItems: catalog.items.map(EMOrderTaking.MenuItem.init),
            departments: Array(Set(departments)).sorted(),
            priceLists: catalog.priceLists.map(EMOrderTaking.PriceList.init),
            comboGroups: catalog.comboGroups.map(EMOrderTaking.ComboGroup.init),
            comboOptions: catalog.comboOptions.map(EMOrderTaking.ComboOption.init)
        )
    }
}

extension OrderTakingDataFailure {
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted
        case .connectivity(let detail) where detail.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted
        case .configuration, .cancelled(.notSent), .connectivity, .backend:
            self = .unavailable
        case .unauthenticated, .forbidden:
            self = .unauthorized
        case .invalidResponse:
            self = .invalidResponse
        case .validation(let detail):
            self = .rejected(code: detail.diagnosticCode)
        case .conflict(let detail):
            self = .rejected(code: detail.diagnosticCode)
        case .notFound:
            self = .rejected(code: "not-found")
        }
    }
}

extension OrderTransportFailure {
    init(_ error: EMCoreError) {
        switch error {
        case .forbidden:
            self = .rejected(OrderRejection(code: "forbidden"))
        case .validation(let detail):
            self = .rejected(OrderRejection(code: detail.diagnosticCode))
        case .notFound:
            self = .rejected(OrderRejection(code: "not-found"))
        case .conflict(let detail):
            self = .rejected(OrderRejection(code: detail.diagnosticCode))
        case .connectivity(let detail):
            self = .unavailable(outcomeMayHaveCommitted: detail.disposition == .mayHaveCommitted)
        case .cancelled(let disposition):
            self = .unavailable(outcomeMayHaveCommitted: disposition == .mayHaveCommitted)
        case .configuration, .unauthenticated, .invalidResponse, .backend:
            self = .unavailable(outcomeMayHaveCommitted: false)
        }
    }
}

extension EMOrderTaking.Allergen {
    init(_ value: EMCoreDomain.Allergen) {
        switch value {
        case .glutine: self = .glutine
        case .crostacei: self = .crostacei
        case .uova: self = .uova
        case .pesce: self = .pesce
        case .arachidi: self = .arachidi
        case .soia: self = .soia
        case .latte: self = .latte
        case .fruttaAGuscio: self = .fruttaAGuscio
        case .sedano: self = .sedano
        case .senape: self = .senape
        case .sesamo: self = .sesamo
        case .solfiti: self = .solfiti
        case .lupini: self = .lupini
        case .molluschi: self = .molluschi
        }
    }
}

extension EMOrderTaking.ComboChoice {
    init(_ value: EMCoreDomain.ComboChoice) {
        self.init(
            groupId: value.groupId,
            menuItemId: value.menuItemId,
            variants: value.chosenVariants.map { EMOrderTaking.OrderVariant($0) }
        )
    }
}

extension EMCoreDomain.ComboChoice {
    init(_ value: EMOrderTaking.ComboChoice) {
        self.init(
            groupId: value.groupId,
            menuItemId: value.menuItemId,
            variants: value.chosenVariants.map { EMCoreDomain.OrderVariant($0) }
        )
    }
}

extension EMOrderTaking.ComboGroup {
    init(_ value: EMCoreDomain.ComboGroup) {
        self.init(
            id: value.id,
            menuItemId: value.menuItemId,
            name: value.name,
            minChoices: value.minChoices,
            maxChoices: value.maxChoices,
            sort: value.sort
        )
    }
}

extension EMOrderTaking.ComboOption {
    init(_ value: EMCoreDomain.ComboOption) {
        self.init(
            id: value.id,
            groupId: value.groupId,
            menuItemId: value.menuItemId,
            priceDeltaCents: value.priceDeltaCents
        )
    }
}

extension EMOrderTaking.MenuCategory {
    init(_ value: EMCoreDomain.MenuCategory) {
        self.init(
            id: value.id,
            name: value.name,
            sort: value.sort
        )
    }
}

extension EMOrderTaking.MenuItem {
    init(_ value: EMCoreDomain.MenuItem) {
        self.init(
            id: value.id,
            categoryId: value.categoryId,
            name: value.name,
            priceCents: value.priceCents,
            vatRate: value.vatRate,
            department: value.department,
            variants: value.variants.map { EMOrderTaking.MenuItem.Variant($0) },
            allergens: value.allergens.map { EMOrderTaking.Allergen($0) },
            soldOut: value.soldOut,
            soldOutAt: value.soldOutAt,
            sort: value.sort,
            variantGroups: value.variantGroups.map {
                .init(name: $0.name, minChoices: $0.minChoices, maxChoices: $0.maxChoices)
            }
        )
    }
}

extension EMOrderTaking.NewOrderLine {
    init(_ value: EMCoreDomain.NewOrderLine) {
        self.init(
            menuItemId: value.menuItemId,
            quantity: value.quantity,
            variants: value.variants.map { EMOrderTaking.OrderVariant($0) },
            note: value.note,
            course: value.course,
            nameOverride: value.nameOverride,
            priceOverrideCents: value.priceOverrideCents,
            choices: value.choices.map { EMOrderTaking.ComboChoice($0) }
        )
    }
}

extension EMCoreDomain.NewOrderLine {
    init(_ value: EMOrderTaking.NewOrderLine) {
        self.init(
            menuItemId: value.menuItemId,
            quantity: value.quantity,
            variants: value.variants.map { EMCoreDomain.OrderVariant($0) },
            note: value.note,
            course: value.course,
            nameOverride: value.nameOverride,
            priceOverrideCents: value.priceOverrideCents,
            choices: value.choices.map { EMCoreDomain.ComboChoice($0) }
        )
    }
}

extension EMOrderTaking.Order {
    init(_ value: EMCoreDomain.Order) {
        self.init(
            id: value.id,
            tableId: value.tableId,
            channel: EMOrderTaking.OrderChannel(value.channel),
            covers: value.covers,
            coverChargeCents: value.coverChargeCents,
            waiterId: value.waiterId,
            priceListId: value.priceListId,
            status: EMOrderTaking.OrderStatus(value.status),
            settledCustomerId: value.settledCustomerId,
            openedAt: value.openedAt,
            closedAt: value.closedAt,
            discountCents: value.discountCents,
            tipCents: value.tipCents
        )
    }
}

extension EMOrderTaking.OrderChannel {
    init(_ value: EMCoreDomain.OrderChannel) {
        switch value {
        case .sala: self = .sala
        case .asporto: self = .asporto
        case .delivery: self = .delivery
        }
    }
}

extension EMCoreDomain.OrderChannel {
    init(_ value: EMOrderTaking.OrderChannel) {
        switch value {
        case .sala: self = .sala
        case .asporto: self = .asporto
        case .delivery: self = .delivery
        }
    }
}

extension EMOrderTaking.OrderLine {
    init(_ value: EMCoreDomain.OrderLine) {
        self.init(
            id: value.id,
            orderId: value.orderId,
            menuItemId: value.menuItemId,
            itemName: value.itemName,
            unitPriceCents: value.unitPriceCents,
            department: value.department,
            vatRate: value.vatRate,
            quantity: value.quantity,
            variants: value.variants.map { EMOrderTaking.OrderVariant($0) },
            note: value.note,
            course: value.course,
            status: EMOrderTaking.OrderLineStatus(value.status),
            createdAt: value.createdAt,
            parentLineId: value.parentLineId,
            isHeld: value.held ?? false
        )
    }
}

extension EMOrderTaking.OrderLineStatus {
    init(_ value: EMCoreDomain.OrderLineStatus) {
        switch value {
        case .inviata: self = .inviata
        case .inPreparazione: self = .inPreparazione
        case .pronta: self = .pronta
        case .servita: self = .servita
        }
    }
}

extension EMOrderTaking.OrderStatus {
    init(_ value: EMCoreDomain.OrderStatus) {
        switch value {
        case .aperto: self = .aperto
        case .chiuso: self = .chiuso
        case .annullato: self = .annullato
        }
    }
}

extension EMOrderTaking.OrderVariant {
    init(_ value: EMCoreDomain.OrderVariant) {
        self.init(
            name: value.name,
            priceDeltaCents: value.priceDeltaCents
        )
    }
}

extension EMCoreDomain.OrderVariant {
    init(_ value: EMOrderTaking.OrderVariant) {
        self.init(
            name: value.name,
            priceDeltaCents: value.priceDeltaCents
        )
    }
}

extension EMOrderTaking.PriceList {
    init(_ value: EMCoreDomain.PriceList) {
        self.init(
            id: value.id,
            name: value.name,
            channel: value.channel.map { EMOrderTaking.OrderChannel($0) },
            activeFrom: value.activeFrom.flatMap(ServiceTime.init(postgresTime:)),
            activeTo: value.activeTo.flatMap(ServiceTime.init(postgresTime:)),
            weekdays: value.weekdays.map { $0.compactMap(ServiceWeekday.init(rawValue:)) },
            isDefault: value.isDefault
        )
    }
}

extension EMOrderTaking.PriceListItem {
    init(_ value: EMCoreDomain.PriceListItem) {
        self.init(
            priceListId: value.priceListId,
            menuItemId: value.menuItemId,
            priceCents: value.priceCents
        )
    }
}

extension EMOrderTaking.MenuItem.Variant {
    init(_ value: EMCoreDomain.MenuItem.Variant) {
        self.init(
            name: value.name,
            priceDeltaCents: value.priceDeltaCents,
            group: value.group
        )
    }
}


extension ServiceTime {
    /// Una colonna `time` di Postgres, come la serializza EMCore: `HH:MM:SS`,
    /// con eventuali frazioni di secondo che il listino non usa.
    init?(postgresTime text: String) {
        let parts = text.split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1])
        else { return nil }
        let second = parts.count > 2 ? Int(Double(parts[2]) ?? 0) : 0
        guard let time = try? ServiceTime(hour: hour, minute: minute, second: second) else {
            return nil
        }
        self = time
    }
}
