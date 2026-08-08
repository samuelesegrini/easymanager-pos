internal import SwiftUI
internal import EMCore

struct CheckoutCustomerSection: View {
    let model: CheckoutModel
    @Binding var pointsToRedeem: Int
    let scannerAvailable: Bool
    @Binding var showCardEntry: Bool
    @Binding var showSuspended: Bool
    let scanCard: () async -> Void

    var body: some View {
        Section("Cliente") {
            if let cliente = model.customer {
                CheckoutAttachedCustomerSection(
                    model: model,
                    customer: cliente,
                    pointsToRedeem: $pointsToRedeem,
                    showSuspended: $showSuspended
                )
            } else {
                if scannerAvailable {
                    AsyncButton("Tessera cliente", systemImage: "qrcode.viewfinder") {
                        await scanCard()
                    }
                } else {
                    Button("Tessera cliente", systemImage: "qrcode.viewfinder") {
                        showCardEntry = true
                    }
                }
            }
        }
    }
}

private struct CheckoutAttachedCustomerSection: View {
    let model: CheckoutModel
    let customer: CustomerPoints
    @Binding var pointsToRedeem: Int
    @Binding var showSuspended: Bool

    var body: some View {
        CheckoutCustomerRow(customer: customer)
        if model.redeemablePoints > 0 {
            CheckoutRedeemPointsControls(
                model: model,
                pointsToRedeem: $pointsToRedeem
            )
        }
        if model.outstanding > .zero && !model.isSuspended {
            AsyncButton("Lascia in sospeso su \(customer.name)", systemImage: "clock.arrow.circlepath") {
                try await model.suspend()
                showSuspended = true
            }
        }
        Button("Togli cliente", role: .destructive) {
            model.attachCustomer(nil)
        }
        .disabled(model.isSuspended)
    }
}

private struct CheckoutCustomerRow: View {
    let customer: CustomerPoints

    var body: some View {
        HStack {
            Text(customer.name)
            Spacer()
            Text("\(customer.punti) punti")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }
}

private struct CheckoutRedeemPointsControls: View {
    let model: CheckoutModel
    @Binding var pointsToRedeem: Int

    var body: some View {
        Stepper("Riscatta \(pointsToRedeem) punti",
                value: $pointsToRedeem,
                in: 0...model.redeemablePoints)
        AsyncButton("Applica sconto") {
            await model.redeem(points: pointsToRedeem)
            pointsToRedeem = 0
        }
        .disabled(pointsToRedeem == 0)
    }
}
