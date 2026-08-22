public import SwiftUI
internal import EMDesignSystem
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

/// Display cliente read-only per totale, pagamenti e residuo.
///
/// Le app host possono mostrarlo su una scena separata o su un monitor cliente
/// senza esporre azioni operative del cassiere.
public struct CheckoutCustomerDisplayView: View {
    private let courtesyBill: CheckoutCourtesyBill

    public init(courtesyBill: CheckoutCourtesyBill) {
        self.courtesyBill = courtesyBill
    }

    public init(session: CheckoutSession, registerSummary: CheckoutRegisterSummary) {
        self.courtesyBill = CheckoutCourtesyBill(session: session, registerSummary: registerSummary)
    }

    public var body: some View {
        List {
            Section(String(localized: "Conto", bundle: .module)) {
                ForEach(courtesyBill.lines, id: \.id) { line in
                    CheckoutCustomerDisplayLineRow(line: line)
                }
                if courtesyBill.coverCharge > .zero {
                    CheckoutCustomerDisplayAmountRow(title: "Coperto", amount: courtesyBill.coverCharge)
                }
            }
            Section(String(localized: "Totale", bundle: .module)) {
                CheckoutCustomerDisplayAmountRow(title: "Totale", amount: courtesyBill.total)
                if courtesyBill.paidTotal > .zero {
                    CheckoutCustomerDisplayAmountRow(title: "Pagato", amount: courtesyBill.paidTotal)
                }
                CheckoutCustomerDisplayAmountRow(title: "Resta", amount: courtesyBill.outstanding)
            }
            if let customerName = courtesyBill.customerName {
                Section(String(localized: "Cliente", bundle: .module)) {
                    Label(customerName, systemImage: "person.crop.circle")
                }
            }
        }
    }
}

private struct CheckoutCustomerDisplayLineRow: View {
    let line: BillItem

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(line.name)
                Text("\(line.quantity)x", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            EMMoneyText(cents: line.total.cents)
                .monospacedDigit()
        }
    }
}

private struct CheckoutCustomerDisplayAmountRow: View {
    let title: String
    let amount: Money

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            EMMoneyText(cents: amount.cents)
                .monospacedDigit()
        }
    }
}
