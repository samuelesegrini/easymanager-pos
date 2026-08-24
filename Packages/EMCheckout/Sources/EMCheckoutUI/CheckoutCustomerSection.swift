internal import SwiftUI
internal import EMCheckout
internal import EMLoyalty

struct CheckoutCustomerSection: View {
    let customer: CustomerPoints?
    let capabilities: CheckoutCapabilities
    let redeemablePoints: Int
    let isSuspended: Bool
    let actions: CheckoutActions
    @Binding var pointsToRedeem: Int
    let scannerAvailable: Bool
    @Binding var showCardEntry: Bool

    var body: some View {
        Section(String(localized: "Cliente", bundle: .module)) {
            if let cliente = customer {
                CheckoutAttachedCustomerSection(
                    capabilities: capabilities,
                    redeemablePoints: redeemablePoints,
                    isSuspended: isSuspended,
                    actions: actions,
                    customer: cliente,
                    pointsToRedeem: $pointsToRedeem
                )
            } else {
                if scannerAvailable {
                    AsyncButton(String(localized: "Tessera cliente", bundle: .module), systemImage: "qrcode.viewfinder") {
                        try? await actions.run(.scanCard)
                    }
                } else {
                    Button(String(localized: "Tessera cliente", bundle: .module), systemImage: "qrcode.viewfinder") {
                        showCardEntry = true
                    }
                }
            }
        }
    }
}

private struct CheckoutAttachedCustomerSection: View {
    let capabilities: CheckoutCapabilities
    let redeemablePoints: Int
    let isSuspended: Bool
    let actions: CheckoutActions
    let customer: CustomerPoints
    @Binding var pointsToRedeem: Int

    var body: some View {
        CheckoutCustomerRow(customer: customer)
        if capabilities.canRedeemPoints {
            CheckoutRedeemPointsControls(
                redeemablePoints: redeemablePoints,
                redeem: { try? await actions.run(.redeem(points: $0)) },
                pointsToRedeem: $pointsToRedeem
            )
        }
        if capabilities.canSuspend && !isSuspended {
            AsyncButton(String(localized: "Lascia in sospeso su \(customer.name)", bundle: .module), systemImage: "clock.arrow.circlepath") {
                try await actions.run(.suspend)
            }
        }
        AsyncButton(String(localized: "Togli cliente", bundle: .module), role: .destructive) {
            try? await actions.run(.attachCustomer(nil))
        }
        .disabled(isSuspended)
    }
}

private struct CheckoutCustomerRow: View {
    let customer: CustomerPoints

    var body: some View {
        HStack {
            Text(customer.name)
            Spacer()
            Text("\(customer.punti) punti", bundle: .module)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

private struct CheckoutRedeemPointsControls: View {
    let redeemablePoints: Int
    let redeem: (Int) async -> Void
    @Binding var pointsToRedeem: Int

    var body: some View {
        Stepper(String(localized: "Riscatta \(pointsToRedeem) punti", bundle: .module),
                value: $pointsToRedeem,
                in: 0...redeemablePoints)
        AsyncButton(String(localized: "Applica sconto", bundle: .module)) {
            await redeem(pointsToRedeem)
            pointsToRedeem = 0
        }
        .disabled(pointsToRedeem == 0)
    }
}
