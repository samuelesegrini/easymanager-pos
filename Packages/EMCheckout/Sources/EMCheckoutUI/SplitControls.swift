internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem
internal import EMMoney

/// I controlli "alla romana": scegli in quanti, e paga UNA quota per volta col
/// metodo scelto. Le quote sommano esatte (resto sulle prime), da `splitEqually`.
struct SplitControls: View {
    let bill: Bill
    let outstanding: Money
    let capabilities: CheckoutCapabilities
    @Binding var ways: Int
    let onPay: (Money, CheckoutPaymentMethod) async -> Void
    @State private var split = ItemSplit()
    /// L'importo «per piatti» mandato in cassa e non ancora visto sul residuo.
    ///
    /// I comandi della cassa non dicono se il pagamento è riuscito: lo dice il
    /// residuo quando scende di quella cifra. Fino ad allora i piatti restano
    /// da pagare, perché un POS rifiutato non deve farli sparire.
    @State private var awaiting: Money?
    /// Gli importi già pagati per piatti, per riconoscere un annullo.
    @State private var settled: [Money] = []

    private var quota: Money { splitEqually(outstanding, ways: max(1, ways)).first ?? outstanding }
    private var share: Money { split.amount(in: bill, outstanding: outstanding) }
    private var openLines: [BillItem] {
        // Le scelte di un menù composto valgono zero: si pagano col loro menù.
        bill.lines.filter { $0.unitPrice > .zero && split.remaining($0) > 0 }
    }

    var body: some View {
        Stepper(String(localized: "Alla romana in \(ways)", bundle: .module), value: $ways, in: 2...12)
        HStack {
            HStack(spacing: 4) {
                Text("Quota", bundle: .module)
                EMMoneyText(cents: quota.cents)
            }
            Spacer()
            if capabilities.canTakeCash {
                AsyncButton(String(localized: "Contanti", bundle: .module)) { awaiting = nil; await onPay(quota, .contanti) }
            }
            if capabilities.canTakeElectronic {
                AsyncButton(String(localized: "Elettronico", bundle: .module)) { awaiting = nil; await onPay(quota, .pos) }
            }
        }
        // Senza uno stile proprio il tocco sulla riga li aziona tutti e due.
        .buttonStyle(.bordered)
        if !bill.lines.isEmpty {
            DisclosureGroup(String(localized: "Per piatti", bundle: .module)) {
                ForEach(openLines) { line in
                    Stepper(value: quantity(of: line), in: 0...split.remaining(line)) {
                        HStack {
                            Text("\(split.selection(line)) di \(split.remaining(line)) · \(line.name)", bundle: .module)
                            Spacer()
                            EMMoneyText(cents: line.unitPrice.cents)
                        }
                    }
                }
                let covers = split.remainingCovers(in: bill)
                if covers > 0 {
                    Stepper(value: selectedCovers, in: 0...covers) {
                        HStack {
                            Text("\(split.selectedCovers(in: bill)) di \(covers) · Coperto", bundle: .module)
                            Spacer()
                            EMMoneyText(cents: bill.coverChargeCents)
                        }
                    }
                }
                HStack {
                    Text("Selezione", bundle: .module)
                    Spacer()
                    EMMoneyText(cents: share.cents)
                }
                if capabilities.canTakeCash {
                    AsyncButton(String(localized: "Contanti piatti", bundle: .module)) { await pay(.contanti) }
                        .disabled(share <= .zero)
                }
                if capabilities.canTakeElectronic {
                    AsyncButton(String(localized: "Elettronico piatti", bundle: .module)) { await pay(.pos) }
                        .disabled(share <= .zero)
                }
            }
            .onChange(of: outstanding) { before, after in
                if let paid = awaiting, before - after == paid {
                    split.markPaid(in: bill)
                    settled.append(paid)
                    awaiting = nil
                } else if let last = settled.last, after - before == last {
                    split.undoLastPaid()
                    settled.removeLast()
                }
            }
        }
    }

    private func pay(_ method: CheckoutPaymentMethod) async {
        let amount = share
        awaiting = amount
        await onPay(amount, method)
    }

    private func quantity(of line: BillItem) -> Binding<Int> {
        Binding { split.selection(line) } set: {
            awaiting = nil
            split.select($0, of: line)
        }
    }

    private var selectedCovers: Binding<Int> {
        Binding { split.selectedCovers(in: bill) } set: {
            awaiting = nil
            split.selectCovers($0, in: bill)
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
