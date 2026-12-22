internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem
internal import EMMoney

extension CheckoutPhase {
    var title: String {
        switch self {
        case .idle:
            String(localized: "In attesa", bundle: .module)
        case .loading:
            String(localized: "Caricamento conto", bundle: .module)
        case .ready:
            String(localized: "Pronto per incassare", bundle: .module)
        case .partiallyPaid(let outstanding):
            String(localized: "Pagamento parziale: restano \(EMMoneyFormat.testo(cents: outstanding.cents))", bundle: .module)
        case .fullyPaidNotFiscalized:
            String(localized: "Conto coperto, scontrino da battere", bundle: .module)
        case .closedWithoutReceipt:
            String(localized: "Chiuso senza scontrino, da regolarizzare", bundle: .module)
        case .terminalPaymentPending(let attempt):
            String(localized: "Pagamento con carta da verificare: \(EMMoneyFormat.testo(cents: attempt.amount.cents))", bundle: .module)
        case .fiscalEmissionPending(let kind):
            String(localized: "Emissione \(kind.rawValue) in corso", bundle: .module)
        case .settled(let emission):
            String(localized: "Chiuso con documento \(emission.documentNumber)", bundle: .module)
        case .suspended(let emission):
            String(localized: "Sospeso con documento \(emission.documentNumber)", bundle: .module)
        case .needsReconciliation(let emission):
            String(localized: "Documento \(emission.documentNumber) da riconciliare", bundle: .module)
        case .failed(let failure):
            failure.displayMessage
        }
    }

    var systemImage: String {
        switch self {
        case .idle, .ready:
            "circle"
        case .loading, .fiscalEmissionPending:
            "hourglass"
        case .partiallyPaid:
            "circle.lefthalf.filled"
        case .fullyPaidNotFiscalized:
            "receipt"
        case .settled:
            "checkmark.seal"
        case .terminalPaymentPending:
            "creditcard.trianglebadge.exclamationmark"
        case .closedWithoutReceipt:
            "exclamationmark.square"
        case .suspended:
            "clock.arrow.circlepath"
        case .needsReconciliation:
            "wrench.and.screwdriver"
        case .failed:
            "exclamationmark.triangle"
        }
    }

    var tint: AnyShapeStyle {
        switch self {
        case .failed, .needsReconciliation, .terminalPaymentPending, .closedWithoutReceipt:
            AnyShapeStyle(EMPalette.accento(.attesa))
        case .settled, .suspended:
            AnyShapeStyle(EMPalette.accento(.quiete))
        case .loading, .fiscalEmissionPending:
            AnyShapeStyle(.secondary)
        case .idle, .ready, .partiallyPaid, .fullyPaidNotFiscalized:
            AnyShapeStyle(.primary)
        }
    }
}

extension CheckoutEvent {
    var displayMessage: String {
        switch self {
        case .operationStarted(let operation):
            String(localized: "Operazione avviata: \(operation.displayTitle)", bundle: .module)
        case .loadSucceeded(let session):
            String(localized: "Conto caricato: \(session.bill.lines.count) righe, \(EMMoneyFormat.testo(cents: session.outstanding.cents)) restanti", bundle: .module)
        case .customerAttached(let customer):
            customer.map { "Cliente agganciato: \($0.name)" } ?? "Cliente rimosso"
        case .cardNotFound:
            String(localized: "Tessera non trovata", bundle: .module)
        case .paymentRecorded(let method, let amount, _):
            String(localized: "Pagamento \(method.rawValue): \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
        case .paymentVoided(let payment, _):
            String(localized: "Pagamento annullato: \(EMMoneyFormat.testo(cents: payment.amountCents))", bundle: .module)
        case .terminalPaymentCleared(let attempt):
            String(localized: "Verificato: \(EMMoneyFormat.testo(cents: attempt.amount.cents)) non pagati con carta", bundle: .module)
        case .closedWithoutReceipt(let amount):
            String(localized: "Chiuso senza scontrino: \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
        case .discountApplied(let amount, _):
            amount > .zero
                ? String(localized: "Sconto applicato: \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
                : String(localized: "Sconto rimosso", bundle: .module)
        case .tipRecorded(let amount, _):
            String(localized: "Mancia: \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
        case .changeDue(let amount):
            String(localized: "Resto dovuto: \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
        case .fiscalEmissionStarted(let kind):
            String(localized: "Emissione fiscale avviata: \(kind.rawValue)", bundle: .module)
        case .fiscalEmissionSucceeded(let emission):
            String(localized: "Documento fiscale emesso: \(emission.documentNumber)", bundle: .module)
        case .reconciliationRequired(let emission):
            String(localized: "Riconciliazione richiesta: \(emission.documentNumber)", bundle: .module)
        case .operationFailed(let operation, let failure):
            String(localized: "\(operation.displayTitle) fallita: \(failure.displayMessage)", bundle: .module)
        case .phaseChanged(let phase):
            String(localized: "Stato: \(phase.title)", bundle: .module)
        case .repairAttempted(let suggestion, let attempt):
            String(localized: "Recupero \(attempt): \(suggestion.displayMessage)", bundle: .module)
        case .repairSucceeded(let suggestion, let attempts):
            String(localized: "Recupero riuscito dopo \(attempts) tentativi: \(suggestion.displayMessage)", bundle: .module)
        case .repairExhausted(let suggestion, let attempts):
            String(localized: "Recupero esaurito dopo \(attempts) tentativi: \(suggestion.displayMessage)", bundle: .module)
        case .protectedRepairDeferred(let suggestion):
            String(localized: "Conferma operatore richiesta: \(suggestion.displayMessage)", bundle: .module)
        }
    }

    var systemImage: String {
        switch self {
        case .operationStarted:
            "play.circle"
        case .loadSucceeded:
            "tray.and.arrow.down"
        case .customerAttached:
            "person.crop.circle"
        case .cardNotFound:
            "questionmark.app"
        case .discountApplied:
            "tag"
        case .tipRecorded:
            "hands.clap"
        case .paymentRecorded:
            "creditcard"
        case .paymentVoided:
            "arrow.uturn.backward"
        case .changeDue:
            "arrow.uturn.backward"
        case .terminalPaymentCleared:
            "creditcard"
        case .closedWithoutReceipt:
            "exclamationmark.square"
        case .fiscalEmissionStarted:
            "printer"
        case .fiscalEmissionSucceeded:
            "checkmark.seal"
        case .reconciliationRequired:
            "wrench.and.screwdriver"
        case .operationFailed:
            "exclamationmark.triangle"
        case .phaseChanged:
            "arrow.triangle.2.circlepath"
        case .repairAttempted:
            "arrow.clockwise"
        case .repairSucceeded:
            "wrench.and.screwdriver.fill"
        case .repairExhausted, .protectedRepairDeferred:
            "person.badge.shield.checkmark"
        }
    }

    var tint: AnyShapeStyle {
        switch self {
        case .operationFailed, .reconciliationRequired, .closedWithoutReceipt, .repairExhausted, .protectedRepairDeferred:
            AnyShapeStyle(EMPalette.accento(.attesa))
        case .paymentRecorded, .fiscalEmissionSucceeded, .customerAttached, .tipRecorded, .repairSucceeded:
            AnyShapeStyle(EMPalette.accento(.quiete))
        case .paymentVoided, .operationStarted, .loadSucceeded, .changeDue, .fiscalEmissionStarted, .cardNotFound,
             .phaseChanged, .discountApplied, .terminalPaymentCleared,
             .repairAttempted:
            AnyShapeStyle(.secondary)
        }
    }
}

extension CheckoutOperation {
    var displayTitle: String {
        switch self {
        case .load:
            String(localized: "caricamento", bundle: .module)
        case .attachCustomer:
            String(localized: "cliente", bundle: .module)
        case .attachCard:
            String(localized: "tessera", bundle: .module)
        case .redeemPoints:
            String(localized: "punti", bundle: .module)
        case .applyDiscount:
            String(localized: "sconto", bundle: .module)
        case .recordTip:
            String(localized: "mancia", bundle: .module)
        case .recordPayment(let method):
            String(localized: "pagamento \(method.rawValue)", bundle: .module)
        case .electronicPayment:
            String(localized: "pagamento elettronico", bundle: .module)
        case .verifyElectronicPayment:
            String(localized: "verifica pagamento con carta", bundle: .module)
        case .closeWithoutReceipt:
            String(localized: "chiusura senza scontrino", bundle: .module)
        case .voidLastPayment:
            String(localized: "annullo pagamento", bundle: .module)
        case .settle:
            String(localized: "saldo", bundle: .module)
        case .suspend:
            String(localized: "sospeso", bundle: .module)
        }
    }
}
