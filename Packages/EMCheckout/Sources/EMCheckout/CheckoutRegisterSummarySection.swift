internal import SwiftUI
internal import EMDesignSystem
internal import EMCoreDomain
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

struct CheckoutRegisterSummarySection: View {
    let summary: CheckoutRegisterSummary

    var body: some View {
        if summary.paidTotal > .zero || summary.lastChangeDue > .zero {
            Section(String(localized: "Incassi", bundle: .module)) {
                CheckoutRegisterTotalRow(title: "Incassato", amount: summary.paidTotal, systemImage: "sum")
                ForEach(PaymentMethodDB.allCases, id: \.rawValue) { method in
                    let amount = summary.total(for: method)
                    if amount > .zero {
                        CheckoutRegisterTotalRow(title: method.displayTitle, amount: amount, systemImage: method.systemImage)
                    }
                }
                if summary.lastChangeDue > .zero {
                    CheckoutRegisterTotalRow(title: "Resto", amount: summary.lastChangeDue, systemImage: "arrow.uturn.backward")
                }
            }
        }
    }
}

private struct CheckoutRegisterTotalRow: View {
    let title: String
    let amount: Money
    let systemImage: String

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            EMMoneyText(cents: amount.cents)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}
