internal import SwiftUI
internal import EMCheckout

struct CheckoutRepairSection: View {
    let suggestions: [CheckoutRepairSuggestion]
    let reload: () async -> Void

    var body: some View {
        if !suggestions.isEmpty {
            Section(String(localized: "Recupero", bundle: .module)) {
                ForEach(suggestions) { suggestion in
                    CheckoutRepairSuggestionRow(suggestion: suggestion, reload: reload)
                }
            }
        }
    }
}

private struct CheckoutRepairSuggestionRow: View {
    let suggestion: CheckoutRepairSuggestion
    let reload: () async -> Void

    var body: some View {
        if suggestion == .reloadSession {
            AsyncButton(String(localized: "Ricarica conto", bundle: .module), systemImage: "arrow.clockwise") {
                await reload()
            }
        } else {
            Label(suggestion.displayMessage, systemImage: suggestion.systemImage)
                .foregroundStyle(.secondary)
        }
    }
}

private extension CheckoutRepairSuggestion {
    var systemImage: String {
        switch self {
        case .reloadSession:
            "arrow.clockwise"
        case .attachCustomer:
            "person.crop.circle.badge.plus"
        case .collectOutstanding:
            "banknote"
        case .reduceTenderedAmount:
            "minus.circle"
        case .reduceDiscount:
            "tag"
        case .useAvailablePaymentMethods:
            "creditcard"
        case .updatePaymentPolicy:
            "slider.horizontal.3"
        case .configureElectronicPayment:
            "cable.connector"
        case .verifyTerminalPayment:
            "creditcard.trianglebadge.exclamationmark"
        case .reconcileFiscalEmission:
            "wrench.and.screwdriver"
        case .inspectHardware:
            "printer"
        case .inspectRepository:
            "externaldrive.badge.exclamationmark"
        case .fixBillData:
            "list.bullet.clipboard"
        case .manualReview:
            "person.text.rectangle"
        }
    }
}
