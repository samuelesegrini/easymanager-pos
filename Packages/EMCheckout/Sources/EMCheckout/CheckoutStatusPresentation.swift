internal import SwiftUI
internal import EMHardwareKit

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
            String(localized: "Pagamento parziale: restano \(outstanding.formatted()) €", bundle: .module)
        case .fullyPaidNotFiscalized:
            String(localized: "Conto coperto, scontrino da battere", bundle: .module)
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
        case .suspended:
            "clock.arrow.circlepath"
        case .needsReconciliation:
            "wrench.and.screwdriver"
        case .failed:
            "exclamationmark.triangle"
        }
    }

    var tint: Color {
        switch self {
        case .failed, .needsReconciliation:
            .orange
        case .settled, .suspended:
            .green
        case .loading, .fiscalEmissionPending:
            .secondary
        case .idle, .ready, .partiallyPaid, .fullyPaidNotFiscalized:
            .primary
        }
    }
}

extension CheckoutEvent {
    var displayMessage: String {
        switch self {
        case .operationStarted(let operation):
            String(localized: "Operazione avviata: \(operation.displayTitle)", bundle: .module)
        case .loadSucceeded(let session):
            String(localized: "Conto caricato: \(session.bill.lines.count) righe, \(session.outstanding.formatted()) € restanti", bundle: .module)
        case .customerAttached(let customer):
            customer.map { "Cliente agganciato: \($0.name)" } ?? "Cliente rimosso"
        case .cardNotFound:
            String(localized: "Tessera non trovata", bundle: .module)
        case .paymentRecorded(let method, let amount, _):
            String(localized: "Pagamento \(method.rawValue): \(amount.formatted()) €", bundle: .module)
        case .paymentVoided(let payment, _):
            String(localized: "Pagamento annullato: \(Money(cents: payment.amountCents).formatted()) €", bundle: .module)
        case .changeDue(let amount):
            String(localized: "Resto dovuto: \(amount.formatted()) €", bundle: .module)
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
        case .operatorNoteAdded:
            String(localized: "Nota operatore aggiunta", bundle: .module)
        case .sessionLockChanged(let status):
            String(localized: "Lock sessione: \(status.displayMessage)", bundle: .module)
        case .offlineCommandQueued(let command):
            String(localized: "Coda offline: \(command.displayMessage)", bundle: .module)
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
        case .paymentRecorded:
            "creditcard"
        case .paymentVoided:
            "arrow.uturn.backward"
        case .changeDue:
            "arrow.uturn.backward"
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
        case .operatorNoteAdded:
            "note.text"
        case .sessionLockChanged:
            "lock"
        case .offlineCommandQueued:
            "externaldrive.badge.plus"
        }
    }

    var tint: Color {
        switch self {
        case .operationFailed, .reconciliationRequired:
            .orange
        case .paymentRecorded, .fiscalEmissionSucceeded, .customerAttached:
            .green
        case .paymentVoided, .operationStarted, .loadSucceeded, .changeDue, .fiscalEmissionStarted, .cardNotFound,
             .phaseChanged, .operatorNoteAdded, .sessionLockChanged, .offlineCommandQueued:
            .secondary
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
        case .recordPayment(let method):
            String(localized: "pagamento \(method.rawValue)", bundle: .module)
        case .electronicPayment:
            String(localized: "pagamento elettronico", bundle: .module)
        case .voidLastPayment:
            String(localized: "annullo pagamento", bundle: .module)
        case .addOperatorNote:
            String(localized: "nota operatore", bundle: .module)
        case .updateSessionLock:
            String(localized: "lock sessione", bundle: .module)
        case .enqueueOfflineCommand:
            String(localized: "coda offline", bundle: .module)
        case .settle:
            String(localized: "saldo", bundle: .module)
        case .suspend:
            String(localized: "sospeso", bundle: .module)
        }
    }
}
