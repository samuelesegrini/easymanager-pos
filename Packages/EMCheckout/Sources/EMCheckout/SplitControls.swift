internal import SwiftUI
internal import EMDesignSystem
internal import EMCore
internal import EMHardwareKit

/// I controlli "alla romana": scegli in quanti, e paga UNA quota per volta col
/// metodo scelto. Le quote sommano esatte (resto sulle prime), da `splitEqually`.
struct SplitControls: View {
    let outstanding: Money
    @Binding var ways: Int
    let onPay: (Money, PaymentMethodDB) async -> Void

    private var quota: Money { splitEqually(outstanding, ways: max(1, ways)).first ?? outstanding }

    var body: some View {
        Stepper("Alla romana in \(ways)", value: $ways, in: 2...12)
        HStack {
            HStack(spacing: 4) {
                Text("Quota")
                EMMoneyText(cents: quota.cents)
            }
            Spacer()
            AsyncButton("Contanti") { await onPay(quota, .contanti) }
            AsyncButton("Elettronico") { await onPay(quota, .pos) }
        }
    }
}

#if DEBUG
#Preview("Alla romana") {
    @Previewable @State var ways = 3
    Form {
        SplitControls(outstanding: Money(cents: 1000), ways: $ways) { _, _ in }
    }
}
#endif
