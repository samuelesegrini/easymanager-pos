public import EMCheckout
internal import EMFiscalIT
public import EMHardwareKit
public import EMMoney

/// Routes Checkout electronic authorizations through a serialized hardware hub.
public struct HardwareCheckoutPaymentAuthorizer: CheckoutPaymentAuthorizing {
    private let hub: HardwareHub
    private let deviceID: HardwareDeviceID?
    public let displayName: String

    /// - Parameters:
    ///   - hub: The hub that owns the payment device.
    ///   - deviceID: One of its payment devices, or `nil` for the main one.
    ///   - displayName: What the cashier reads when there are several.
    public init(hub: HardwareHub, deviceID: HardwareDeviceID? = nil, displayName: String = "POS") {
        self.hub = hub
        self.deviceID = deviceID
        self.displayName = displayName
    }

    public var terminalID: String {
        get async {
            if let deviceID { return deviceID.rawValue }
            return await hub.paymentDeviceID?.rawValue ?? "terminal"
        }
    }

    public func authorize(_ amount: Money) async throws -> CheckoutPaymentAuthorization {
        let outcome: PaymentOutcome
        do {
            outcome = try await hub.pay(amount, on: deviceID)
        } catch {
            // Un driver lancia solo se l'importo non è mai arrivato: è il
            // contratto di `PaymentDevice/pay(_:)`, e tutto il resto è `.uncertain`.
            throw CheckoutPaymentNotSent(reason: hardwareMessage(error))
        }
        return checkoutAuthorization(outcome)
    }

    public func lastOperation() async throws -> CheckoutTerminalRecord? {
        try await hub.lastPayment(on: deviceID).map {
            CheckoutTerminalRecord(
                authorization: checkoutAuthorization($0.outcome),
                completedAt: $0.completedAt,
                summary: $0.summary
            )
        }
    }
}

private func checkoutAuthorization(_ outcome: PaymentOutcome) -> CheckoutPaymentAuthorization {
    switch outcome {
    case .approved(let reference): .approved(reference: reference)
    case .declined(let reason): .declined(reason: reason)
    case .cancelled: .cancelled
    case .uncertain(let reason): .uncertain(reason: reason)
    }
}

private func hardwareMessage(_ error: any Error) -> String {
    (error as? HardwareIssue)?.displayMessage ?? String(describing: error)
}

/// La RT ha detto di no, o il comando non è mai partito?
///
/// Solo allora si sa che niente è stato stampato. Una rete caduta o una risposta
/// illeggibile lasciano il dubbio: lo scontrino può essere uscito.
private func provesNothingPrinted(_ issue: HardwareIssue) -> Bool {
    switch issue {
    case .misconfigured, .paperOut, .coverOpen, .busy, .rejected, .unsupportedCapability,
         .missingDevice, .deviceNotRegistered, .duplicateDeviceID:
        true
    case .notReachable, .malformedResponse, .unknown:
        false
    }
}

/// Maps Checkout's country-neutral fiscal port to the Italian fiscal package.
public struct HardwareCheckoutFiscalIssuer: CheckoutFiscalIssuing {
    private let hub: HardwareHub

    public init(hub: HardwareHub) {
        self.hub = hub
    }

    public func issue(_ document: CheckoutFiscalDocument) async throws -> CheckoutFiscalIssuance {
        let outcome: FiscalOutcome
        do {
            let hardwareDocument: HardwareFiscalDocument = switch document {
            case .sale(let receipt):
                .sale(try fiscalReceipt(receipt))
            case .refund(let refund):
                .refund(try fiscalRefund(refund))
            }
            outcome = try await hub.issue(hardwareDocument)
        } catch let issue as HardwareIssue where provesNothingPrinted(issue) {
            throw CheckoutFiscalNotPrinted(message: issue.displayMessage)
        }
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
        },
        customer: receipt.customer.map {
            switch $0 {
            case .lottery(let code): .lottery(code)
            case .taxCode(let code): .taxCode(code)
            case .vatNumber(let code): .vatNumber(code)
            }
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
