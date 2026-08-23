internal import SwiftUI
internal import EMDesignSystem
internal import EMCoreDomain
internal import EMHardwareKit
internal import EMFiscalIT
internal import EMMoney

/// I controlli "alla romana": scegli in quanti, e paga UNA quota per volta col
/// metodo scelto. Le quote sommano esatte (resto sulle prime), da `splitEqually`.
struct SplitControls: View {
    let bill: Bill
    let outstanding: Money
    let capabilities: CheckoutCapabilities
    @Binding var ways: Int
    let onPay: (Money, PaymentMethodDB) async -> Void
    @State private var selectedLineIDs = Set<UUID>()

    private var quota: Money { splitEqually(outstanding, ways: max(1, ways)).first ?? outstanding }
    private var selectedSubtotal: Money { min(subtotal(of: selectedLineIDs, in: bill), outstanding) }

    var body: some View {
        Stepper(String(localized: "Alla romana in \(ways)", bundle: .module), value: $ways, in: 2...12)
        HStack {
            HStack(spacing: 4) {
                Text("Quota", bundle: .module)
                EMMoneyText(cents: quota.cents)
            }
            Spacer()
            if capabilities.canTakeCash {
                AsyncButton(String(localized: "Contanti", bundle: .module)) { await onPay(quota, .contanti) }
            }
            if capabilities.canTakeElectronic {
                AsyncButton(String(localized: "Elettronico", bundle: .module)) { await onPay(quota, .pos) }
            }
        }
        if !bill.lines.isEmpty {
            DisclosureGroup(String(localized: "Per righe", bundle: .module)) {
                ForEach(bill.lines) { line in
                    Toggle(isOn: binding(for: line.id)) {
                        HStack {
                            Text("\(line.quantity)x \(line.name)", bundle: .module)
                            Spacer()
                            EMMoneyText(cents: line.total.cents)
                        }
                    }
                }
                HStack {
                    Text("Selezione", bundle: .module)
                    Spacer()
                    EMMoneyText(cents: selectedSubtotal.cents)
                }
                if capabilities.canTakeCash {
                    AsyncButton(String(localized: "Contanti righe", bundle: .module)) { await onPay(selectedSubtotal, .contanti) }
                        .disabled(selectedSubtotal <= .zero)
                }
                if capabilities.canTakeElectronic {
                    AsyncButton(String(localized: "Elettronico righe", bundle: .module)) { await onPay(selectedSubtotal, .pos) }
                        .disabled(selectedSubtotal <= .zero)
                }
            }
        }
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding {
            selectedLineIDs.contains(id)
        } set: { isSelected in
            if isSelected {
                selectedLineIDs.insert(id)
            } else {
                selectedLineIDs.remove(id)
            }
        }
    }
}

#if DEBUG
#Preview("Alla romana") {
    @Previewable @State var ways = 3
    Form {
        SplitControls(
            bill: Bill(lines: [], covers: 0, coverChargeCents: 0, discountCents: 0),
            outstanding: Money(cents: 1000),
            capabilities: checkoutCapabilities(
                for: CheckoutSession(
                    bill: Bill(lines: [], covers: 0, coverChargeCents: 0, discountCents: 0),
                    payments: [],
                    customer: nil,
                    outstanding: Money(cents: 1000),
                    isSuspended: false
                ),
                redeemablePoints: 0
            ),
            ways: $ways
        ) { _, _ in }
    }
}
#endif
