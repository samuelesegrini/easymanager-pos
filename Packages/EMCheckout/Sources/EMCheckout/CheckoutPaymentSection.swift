internal import SwiftUI
internal import EMDesignSystem
internal import EMHardwareKit

struct CheckoutPaymentSection: View {
    let model: CheckoutModel
    @Binding var splitWays: Int
    @Binding var valoreBuono: String
    @Binding var numeroBuoni: Int

    var body: some View {
        if model.outstanding > .zero {
            Section("Incassa") {
                CheckoutFullPaymentButtons(model: model)
                SplitControls(outstanding: model.outstanding, ways: $splitWays) { quota, method in
                    if method == .contanti {
                        await model.takeCash(quota)
                    } else {
                        await model.takeElectronic(quota)
                    }
                }
                CheckoutVoucherControls(
                    model: model,
                    valoreBuono: $valoreBuono,
                    numeroBuoni: $numeroBuoni
                )
            }
        }
    }
}

private struct CheckoutFullPaymentButtons: View {
    let model: CheckoutModel

    var body: some View {
        AsyncButton("Contanti — tutto (\(EMMoney.testo(cents: model.outstanding.cents)))") {
            await model.takeCash(model.outstanding)
        }
        AsyncButton("Elettronico — tutto (\(EMMoney.testo(cents: model.outstanding.cents)))") {
            await model.takeElectronic(model.outstanding)
        }
    }
}

private struct CheckoutVoucherControls: View {
    let model: CheckoutModel
    @Binding var valoreBuono: String
    @Binding var numeroBuoni: Int

    var body: some View {
        DisclosureGroup(String(localized: "Buoni pasto", bundle: .module)) {
            TextField(String(localized: "Valore del buono", bundle: .module),
                      text: $valoreBuono)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            Stepper("\(numeroBuoni) buoni", value: $numeroBuoni, in: 1...20)
            if let valore = Money(euroText: valoreBuono) {
                CheckoutVoucherSubmitButton(
                    model: model,
                    value: valore,
                    count: numeroBuoni,
                    reset: resetVoucherInput
                )
            }
        }
    }

    private func resetVoucherInput() {
        valoreBuono = ""
        numeroBuoni = 1
    }
}

private struct CheckoutVoucherSubmitButton: View {
    let model: CheckoutModel
    let value: Money
    let count: Int
    let reset: () -> Void

    var body: some View {
        let quota = voucherAmount(value: value, count: count, outstanding: model.outstanding)
        AsyncButton("Incassa \(EMMoney.testo(cents: quota.cents))") {
            await model.takeVoucher(value: value, count: count)
            reset()
        }
        .disabled(quota <= .zero)
        if value.cents * count > model.outstanding.cents {
            Text("Il valore in più non si restituisce.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
