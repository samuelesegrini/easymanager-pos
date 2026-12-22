import Foundation
import EMCoreDomain
import EMKitchenDisplay

/// La cucina di EMCore vista dal pacchetto del Kitchen Display.
struct EMCoreKitchenData: KitchenData {
    let kitchen: Kitchen

    func updates(department: String) -> AsyncStream<KitchenUpdate> {
        kitchen.lineUpdates(department: department).bridgedToEssentials(
            value: { KitchenSnapshot(lines: $0.map(EMKitchenDisplay.KitchenLine.init)) },
            failure: KitchenDataFailure.init
        )
    }

    func advance(
        lineID: UUID,
        to status: EMKitchenDisplay.OrderLineStatus
    ) async throws(KitchenDataFailure) {
        do {
            try await kitchen.advance(lineID, to: EMCoreDomain.OrderLineStatus(status))
        } catch {
            throw KitchenDataFailure(error)
        }
    }

    func revert(
        lineID: UUID,
        from current: EMKitchenDisplay.OrderLineStatus,
        to previous: EMKitchenDisplay.OrderLineStatus
    ) async throws(KitchenDataFailure) {
        let tornata: Bool
        do {
            tornata = try await kitchen.revert(
                lineID, from: EMCoreDomain.OrderLineStatus(current),
                to: EMCoreDomain.OrderLineStatus(previous))
        } catch {
            throw KitchenDataFailure(error)
        }
        guard tornata else { throw .lineChanged }
    }
}

extension KitchenDataFailure {
    init(_ failure: EMCoreError) {
        switch failure {
        case .connectivity(let detail) where detail.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted
        case .connectivity:
            self = .unavailable
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted
        case .cancelled(.notSent):
            self = .cancelled
        case .unauthenticated:
            self = .unauthenticated
        case .configuration:
            self = .invalidConfiguration
        case .backend(let detail):
            self = .backend(code: detail.diagnosticCode)
        case .forbidden, .validation, .notFound, .conflict, .invalidResponse:
            self = .backend(code: nil)
        }
    }
}

extension EMKitchenDisplay.KitchenLine {
    init(_ value: EMCoreDomain.KitchenLine) {
        self.init(
            id: value.id,
            orderId: value.orderId,
            itemName: value.itemName,
            quantity: value.quantity,
            variants: value.variants.map { EMKitchenDisplay.OrderVariant($0) },
            note: value.note,
            department: value.department,
            course: value.course,
            status: EMKitchenDisplay.OrderLineStatus(value.status),
            createdAt: value.createdAt,
            channel: EMKitchenDisplay.OrderChannel(value.channel),
            orderOpenedAt: value.orderOpenedAt,
            tableName: value.tableName,
            parentLineId: value.parentLineId,
            firedAt: value.firedAt,
            isHeld: value.held ?? false
        )
    }
}

extension EMKitchenDisplay.OrderChannel {
    init(_ value: EMCoreDomain.OrderChannel) {
        switch value {
        case .sala: self = .sala
        case .asporto: self = .asporto
        case .delivery: self = .delivery
        }
    }
}

extension EMKitchenDisplay.OrderLineStatus {
    init(_ value: EMCoreDomain.OrderLineStatus) {
        switch value {
        case .inviata: self = .inviata
        case .inPreparazione: self = .inPreparazione
        case .pronta: self = .pronta
        case .servita: self = .servita
        }
    }
}

extension EMCoreDomain.OrderLineStatus {
    init(_ value: EMKitchenDisplay.OrderLineStatus) {
        switch value {
        case .inviata: self = .inviata
        case .inPreparazione: self = .inPreparazione
        case .pronta: self = .pronta
        case .servita: self = .servita
        }
    }
}

extension EMKitchenDisplay.OrderVariant {
    init(_ value: EMCoreDomain.OrderVariant) {
        self.init(
            name: value.name,
            priceDeltaCents: value.priceDeltaCents
        )
    }
}

