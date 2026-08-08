internal import SwiftUI

struct CheckoutSettlementSection: View {
    let model: CheckoutModel
    @Binding var showSettled: Bool

    var body: some View {
        if model.outstanding <= .zero {
            if model.isSuspended {
                CheckoutSuspendedSettlementSection(model: model, showSettled: $showSettled)
            } else {
                CheckoutStandardSettlementSection(model: model, showSettled: $showSettled)
            }
        }
    }
}

private struct CheckoutSuspendedSettlementSection: View {
    let model: CheckoutModel
    @Binding var showSettled: Bool

    var body: some View {
        Section {
            AsyncButton("Batti il documento di saldo") {
                try await model.settle()
                showSettled = true
            }
            .checkoutPrimaryActionStyle()
        } footer: {
            Text("Richiama lo scontrino battuto come non riscosso: è il secondo documento che la legge chiede al momento dell'incasso.")
        }
    }
}

private struct CheckoutStandardSettlementSection: View {
    let model: CheckoutModel
    @Binding var showSettled: Bool

    var body: some View {
        Section {
            AsyncButton("Batti scontrino e chiudi") {
                try await model.settle()
                showSettled = true
            }
            .checkoutPrimaryActionStyle()
        }
    }
}

private struct CheckoutPrimaryActionStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, macOS 26, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}

private extension View {
    func checkoutPrimaryActionStyle() -> some View {
        modifier(CheckoutPrimaryActionStyle())
    }
}
