public import EMCheckout
internal import EMFiscalIT
public import EMHardwareKit
public import EMMoney

/// Routes Checkout electronic authorizations through a serialized hardware hub.
public struct HardwareCheckoutPaymentAuthorizer: CheckoutPaymentAuthorizing {
    private let hub: HardwareHub

    public init(hub: HardwareHub) {
        self.hub = hub
    }

    public func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        switch try await hub.pay(amount) {
        case .approved(let reference): .approved(reference: reference)
        case .declined(let reason): .declined(reason: reason)
        case .cancelled: .cancelled
        }
    }
}

/// Maps Checkout's country-neutral fiscal port to the Italian fiscal package.
public struct HardwareCheckoutFiscalIssuer: CheckoutFiscalIssuing {
    private let hub: HardwareHub

    public init(hub: HardwareHub) {
        self.hub = hub
    }

    public func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        let hardwareDocument: HardwareFiscalDocument = switch document {
        case .sale(let receipt):
            .sale(try fiscalReceipt(receipt))
        case .refund(let refund):
            .refund(try fiscalRefund(refund))
        }

        let outcome = try await hub.issue(hardwareDocument)
        return CheckoutFiscalIssuance(
            documentNumber: outcome.documentNumber,
            zNumber: outcome.zNumber,
            transmission: checkoutTransmission(outcome.transmission),
            transmissionDetail: outcome.transmissionDetail,
            rawResponse: outcome.rawResponse
        )
    }
}

private func fiscalReceipt(_ receipt: CheckoutFiscalReceipt) throws -> FiscalReceipt {
    FiscalReceipt(
        lines: try receipt.lines.map(fiscalLine),
        payments: receipt.payments.map {
            FiscalReceipt.Payment(method: fiscalPaymentMethod($0.method), amount: $0.amount)
        },
        reference: receipt.reference.map {
            FiscalReceipt.Reference(documentNumber: $0.documentNumber, date: $0.date)
        }
    )
}

private func fiscalRefund(_ refund: CheckoutFiscalRefund) throws -> FiscalRefund {
    FiscalRefund(
        lines: try refund.lines.map(fiscalLine),
        originalDocumentNumber: refund.originalDocumentNumber,
        originalDate: refund.originalDate
    )
}

private func fiscalLine(_ line: CheckoutFiscalReceipt.Line) throws -> FiscalReceipt.Line {
    try FiscalReceipt.Line(
        description: line.description,
        quantity: line.quantity,
        unitPrice: line.unitPrice,
        department: line.department
    )
}

private func fiscalPaymentMethod(_ method: CheckoutFiscalPaymentMethod) -> PaymentMethod {
    switch method {
    case .contanti: .contanti
    case .elettronico: .elettronico
    case .nonRiscosso: .nonRiscosso
    case .buonoPasto: .buonoPasto
    }
}

private func checkoutTransmission(_ transmission: FiscalTransmission) -> CheckoutFiscalTransmission {
    switch transmission {
    case .sconosciuto: .unknown
    case .ok: .accepted
    case .errore: .rejected
    }
}
