import Foundation
import EMCheckout
import EMCoreDomain
import EMLoyalty
import EMMoney
import EMOrderTaking

extension CheckoutStores {
    /// Il conto, gli incassi e i punti sopra EMCore.
    static func emCore(orders: Orders, ledger: CheckoutLedger, loyalty: Loyalty) -> CheckoutStores {
        CheckoutStores(
            bills: EMCoreCheckoutOrderData(orders: orders),
            payments: EMCoreCheckoutPaymentData(ledger: ledger),
            loyalty: EMCoreCheckoutLoyaltyData(loyalty: loyalty)
        )
    }
}

/// Il conto di un ordine, letto da EMCore.
struct EMCoreCheckoutOrderData: CheckoutOrderDataStore {
    let orders: Orders

    func bill(orderID: UUID) async throws(CheckoutDataFailure) -> CheckoutBillData {
        try await checkoutTranslating {
            let bill = try await orders.bill(orderID: orderID)
            return CheckoutBillData(
                order: EMOrderTaking.Order(bill.order),
                lines: bill.lines.map(EMOrderTaking.OrderLine.init)
            )
        }
    }
}

/// Incassi, documenti fiscali, sconti e mance sul registro di EMCore.
struct EMCoreCheckoutPaymentData: CheckoutCashierAdjustmentDataStore, CheckoutTerminalAttemptDataStore {
    let ledger: CheckoutLedger

    var storeCapabilities: CheckoutStoreCapabilities { [.cashierAdjustments, .terminalAttempts] }

    func payments(orderId: UUID) async throws(CheckoutDataFailure) -> [EMCheckout.Payment] {
        try await checkoutTranslating {
            try await ledger.payments(orderId: orderId).map(EMCheckout.Payment.init)
        }
    }

    func recordPayment(_ payment: CheckoutPaymentIntake) async throws(CheckoutDataFailure) -> UUID {
        try await checkoutTranslating {
            try await ledger.recordPayment(
                orderId: payment.orderID,
                method: PaymentMethodDB(payment.method),
                amountCents: payment.amount.cents,
                posReference: payment.posReference,
                fiscalDocument: payment.fiscalDocument,
                staffId: payment.staffID,
                customerId: payment.customerID
            )
        }
    }

    func stampFiscalDocument(orderId: UUID, document: String) async throws(CheckoutDataFailure) {
        try await checkoutTranslating {
            try await ledger.stampFiscalDocument(orderId: orderId, document: document)
        }
    }

    func suspendOrder(orderId: UUID, customerId: UUID) async throws(CheckoutDataFailure) {
        try await checkoutTranslating {
            try await ledger.suspendOrder(orderId: orderId, customerId: customerId)
        }
    }

    func recordFiscalDocument(_ document: CheckoutFiscalRecord) async throws(CheckoutDataFailure) -> UUID {
        try await checkoutTranslating {
            try await ledger.recordFiscalDocument(
                kind: EMCoreDomain.FiscalDocumentKind(document.kind),
                orderId: document.orderID,
                parentDocumentId: document.parentDocumentID,
                docNumber: document.docNumber,
                totalCents: document.total.cents,
                transmissionStatus: EMCoreDomain.TransmissionStatus(document.transmission.status),
                transmissionDetail: document.transmission.detail,
                rawResponse: document.transmission.rawResponse,
                staffId: document.staffID,
                vatBreakdown: document.vatBreakdown.map { amounts in
                    amounts.map { VATAmount(rate: $0.rate, grossCents: $0.gross.cents) }
                },
                refundMethod: document.refundMethod.flatMap(RefundMethod.init),
                refundedItems: document.refundedItems.map { items in
                    items.map { RefundedItem(id: $0.id, quantity: $0.quantity) }
                }
            )
        }
    }

    func fiscalDocuments(orderId: UUID) async throws(CheckoutDataFailure) -> [EMCheckout.FiscalDocument] {
        try await checkoutTranslating {
            try await ledger.fiscalDocuments(orderId: orderId).map(EMCheckout.FiscalDocument.init)
        }
    }

    func applyDiscount(
        orderId: UUID, discountCents: Int, staffId: UUID?, reason: String?
    ) async throws(CheckoutDataFailure) {
        try await checkoutTranslating {
            try await ledger.applyDiscount(
                orderId: orderId, discountCents: discountCents, staffId: staffId, reason: reason
            )
        }
    }

    func recordTip(orderId: UUID, amountCents: Int, staffId: UUID?) async throws(CheckoutDataFailure) {
        try await checkoutTranslating {
            try await ledger.recordTip(orderId: orderId, amountCents: amountCents, staffId: staffId)
        }
    }

    func openTerminalAttempt(
        orderId: UUID
    ) async throws(CheckoutDataFailure) -> CheckoutTerminalAttempt? {
        try await checkoutTranslating {
            try await ledger.openPosAttempt(orderId: orderId).map(CheckoutTerminalAttempt.init)
        }
    }

    func beginTerminalAttempt(
        _ attempt: CheckoutTerminalAttempt, staffId: UUID?
    ) async throws(CheckoutDataFailure) {
        try await checkoutTranslating {
            try await ledger.beginPosAttempt(
                id: attempt.id, orderId: attempt.orderID, amountCents: attempt.amount.cents,
                terminal: attempt.terminalID, staffId: staffId
            )
        }
    }

    func closeTerminalAttempt(
        id: UUID, resolution: CheckoutTerminalResolution, staffId: UUID?, customerId: UUID?
    ) async throws(CheckoutDataFailure) {
        let esito = resolution.perIlRegistro
        do {
            try await ledger.closePosAttempt(
                id: id, status: esito.stato, reference: esito.riferimento,
                detail: esito.dettaglio, staffId: staffId, customerId: customerId
            )
        } catch .conflict {
            // L'unico conflitto possibile qui è un riferimento già usato.
            throw .duplicatePaymentReference
        } catch {
            throw CheckoutDataFailure(error)
        }
    }
}

extension CheckoutTerminalAttempt {
    init(_ value: PosAttempt) {
        self.init(
            id: value.id, orderID: value.orderId, amount: Money(cents: value.amountCents),
            terminalID: value.terminal, startedAt: value.startedAt,
            reference: value.reference, detail: value.detail
        )
    }
}

extension CheckoutTerminalResolution {
    /// L'esito come lo scrive `close_pos_attempt`.
    var perIlRegistro: (stato: PosAttemptStatus, riferimento: String?, dettaglio: String?) {
        switch self {
        case .approved(let reference): (.approvato, reference, nil)
        case .declined(let reason): (.negato, nil, reason)
        case .cancelled: (.annullato, nil, nil)
        case .notSent(let reason): (.nonInviato, nil, reason)
        case .notPaid: (.nonPagato, nil, nil)
        case .uncertain(let reference, let reason): (.incerto, reference, reason)
        }
    }
}

extension RefundMethod {
    /// Un rimborso torna in contanti o sulla carta: gli altri metodi non hanno
    /// un verso opposto.
    init?(_ value: CheckoutPaymentMethod) {
        switch value {
        case .contanti: self = .contanti
        case .pos: self = .pos
        case .buonoPasto, .altro: return nil
        }
    }
}

/// I punti del cliente al momento di pagare.
struct EMCoreCheckoutLoyaltyData: CheckoutLoyaltyDataStore {
    let loyalty: Loyalty

    func byCard(_ code: String) async throws(CheckoutDataFailure) -> EMLoyalty.CustomerPoints? {
        try await checkoutTranslating { try await loyalty.byCard(code).map(EMLoyalty.CustomerPoints.init) }
    }

    func byId(_ id: UUID) async throws(CheckoutDataFailure) -> EMLoyalty.CustomerPoints? {
        try await checkoutTranslating { try await loyalty.byId(id).map(EMLoyalty.CustomerPoints.init) }
    }

    func settings() async throws(CheckoutDataFailure) -> EMLoyalty.LoyaltySettings {
        try await checkoutTranslating { EMLoyalty.LoyaltySettings(try await loyalty.settings()) }
    }

    func redeemAsPayment(
        customerId: UUID, orderId: UUID, points: Int, staffId: UUID?
    ) async throws(CheckoutDataFailure) -> Int {
        try await checkoutTranslating {
            try await loyalty.redeemAsPayment(
                customerId: customerId, orderId: orderId, points: points, staffId: staffId
            )
        }
    }
}

private func checkoutTranslating<Value: Sendable>(
    _ operation: () async throws -> Value
) async throws(CheckoutDataFailure) -> Value {
    do {
        return try await operation()
    } catch let error as EMCoreError {
        throw CheckoutDataFailure(error)
    } catch {
        throw .backend(String(describing: error))
    }
}

extension CheckoutDataFailure {
    init(_ error: EMCoreError) {
        switch error {
        case .cancelled(.notSent):
            self = .cancelled
        case .cancelled(.mayHaveCommitted):
            self = .mutationMayHaveCommitted("cancelled")
        case .connectivity(let failure) where failure.disposition == .mayHaveCommitted:
            self = .mutationMayHaveCommitted(failure.diagnosticCode ?? "connectivity")
        case .connectivity(let failure):
            self = .connectivity(failure.diagnosticCode)
        case .unauthenticated:
            self = .unauthenticated
        case .forbidden:
            self = .forbidden
        case .configuration(let failure):
            self = .backend(String(describing: failure))
        case .validation(let failure):
            self = .rejected(failure.diagnosticCode)
        case .notFound(let reference):
            self = .rejected("not-found:\(reference.kind)")
        case .conflict(let failure):
            self = .rejected(failure.diagnosticCode)
        case .invalidResponse(let failure):
            self = .invalidResponse(failure.diagnosticCode)
        // Il codice con cui il database dice che c'è una carta in ballo (00041).
        case .backend(let failure) where failure.diagnosticCode == "55006":
            self = .paymentTerminalBusy
        case .backend(let failure):
            self = .backend(failure.diagnosticCode ?? failure.operation)
        }
    }
}

extension EMCheckout.Payment {
    init(_ value: EMCoreDomain.Payment) {
        self.init(
            id: value.id,
            orderId: value.orderId,
            method: CheckoutPaymentMethod(value.method),
            amountCents: value.amountCents,
            posReference: value.posReference,
            fiscalDocument: value.fiscalDocument,
            customerId: value.customerId,
            staffId: value.staffId,
            createdAt: value.createdAt
        )
    }
}

extension CheckoutPaymentMethod {
    init(_ value: PaymentMethodDB) {
        switch value {
        case .contanti: self = .contanti
        case .pos: self = .pos
        case .altro: self = .altro
        case .buonoPasto: self = .buonoPasto
        }
    }
}

extension PaymentMethodDB {
    init(_ value: CheckoutPaymentMethod) {
        switch value {
        case .contanti: self = .contanti
        case .pos: self = .pos
        case .altro: self = .altro
        case .buonoPasto: self = .buonoPasto
        }
    }
}

extension EMCheckout.FiscalDocument {
    init(_ value: EMCoreDomain.FiscalDocument) {
        self.init(
            id: value.id,
            kind: EMCheckout.FiscalDocumentKind(value.kind),
            orderId: value.orderId,
            parentDocumentId: value.parentDocumentId,
            docNumber: value.docNumber,
            docDate: value.docDate,
            totalCents: value.totalCents,
            transmissionStatus: EMCheckout.TransmissionStatus(value.transmissionStatus),
            transmissionDetail: value.transmissionDetail,
            createdAt: value.createdAt,
            refundedItems: value.refundedItems.map { items in
                items.map { CheckoutRefundedItem(id: $0.id, quantity: $0.quantity) }
            }
        )
    }
}

extension EMCheckout.FiscalDocumentKind {
    init(_ value: EMCoreDomain.FiscalDocumentKind) {
        switch value {
        case .scontrino: self = .scontrino
        case .reso: self = .reso
        case .preconto: self = .preconto
        case .saldoSospeso: self = .saldoSospeso
        case .emergenza: self = .emergenza
        }
    }
}

extension EMCoreDomain.FiscalDocumentKind {
    init(_ value: EMCheckout.FiscalDocumentKind) {
        switch value {
        case .scontrino: self = .scontrino
        case .reso: self = .reso
        case .preconto: self = .preconto
        case .saldoSospeso: self = .saldoSospeso
        case .emergenza: self = .emergenza
        }
    }
}

extension EMCheckout.TransmissionStatus {
    init(_ value: EMCoreDomain.TransmissionStatus) {
        switch value {
        case .sconosciuto: self = .sconosciuto
        case .ok: self = .ok
        case .errore: self = .errore
        }
    }
}

extension EMCoreDomain.TransmissionStatus {
    init(_ value: EMCheckout.TransmissionStatus) {
        switch value {
        case .sconosciuto: self = .sconosciuto
        case .ok: self = .ok
        case .errore: self = .errore
        }
    }
}

