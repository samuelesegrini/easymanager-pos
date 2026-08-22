internal import SwiftUI
internal import EMDesignSystem
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

struct CheckoutBillSection: View {
    let bill: Bill

    var body: some View {
        Section(String(localized: "Conto", bundle: .module)) {
            ForEach(bill.lines) { item in
                CheckoutBillItemRow(item: item)
            }
            if bill.coverCharge > .zero {
                CheckoutCoverChargeRow(bill: bill)
            }
        }
    }
}

private struct CheckoutBillItemRow: View {
    let item: BillItem

    var body: some View {
        HStack {
            Text("\(item.quantity)× \(item.name)", bundle: .module)
            Spacer()
            EMMoneyText(cents: item.total.cents)
        }
    }
}

private struct CheckoutCoverChargeRow: View {
    let bill: Bill

    var body: some View {
        HStack {
            Text("\(bill.covers)× \(String(localized: "Coperto", bundle: .module))")
            Spacer()
            EMMoneyText(cents: bill.coverCharge.cents)
        }
    }
}

struct CheckoutOutstandingSection: View {
    let outstanding: Money

    var body: some View {
        Section {
            HStack {
                Text("Resta", bundle: .module).font(.headline)
                Spacer()
                EMMoneyText(cents: outstanding.cents, stile: .totale)
                    .font(.title2.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
    }
}

struct CheckoutFailureSection: View {
    let message: String?

    var body: some View {
        if let message {
            Section { EMNotice(EMNoticeState(.errore, message)) }
        }
    }
}
