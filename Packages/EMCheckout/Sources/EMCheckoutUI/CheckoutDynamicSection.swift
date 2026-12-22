internal import Foundation
internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem
internal import EMMoney

struct CheckoutGuidanceSection: View {
    let phase: CheckoutPhase
    let recommendation: CheckoutActionRecommendation
    let actions: CheckoutActions
    let scannerAvailable: Bool
    @Binding var showCardEntry: Bool

    var body: some View {
        Section(String(localized: "Prossima azione", bundle: .module)) {
            CheckoutPhaseRow(phase: phase)
            CheckoutRecommendedActionRow(
                recommendation: recommendation,
                scannerAvailable: scannerAvailable,
                showCardEntry: $showCardEntry,
                scanCard: { try? await actions.run(.scanCard) },
                settle: { try await actions.run(.settle) },
                suspend: { try await actions.run(.suspend) },
                takeCash: { try? await actions.run(.takeRemainingCash(tendered: $0)) },
                takeElectronic: {
                    try? await actions.run(.takeElectronic($0, manualReference: nil))
                },
                redeemPoints: { try? await actions.run(.redeem(points: $0)) }
            )
        }
    }
}

private struct CheckoutPhaseRow: View {
    let phase: CheckoutPhase

    var body: some View {
        Label(phase.title, systemImage: phase.systemImage)
            .foregroundStyle(phase.tint)
    }
}

private struct CheckoutRecommendedActionRow: View {
    let recommendation: CheckoutActionRecommendation
    let scannerAvailable: Bool
    @Binding var showCardEntry: Bool
    let scanCard: () async -> Void
    let settle: () async throws -> Void
    let suspend: () async throws -> Void
    let takeCash: (Money) async -> Void
    let takeElectronic: (Money) async -> Void
    let redeemPoints: (Int) async -> Void

    var body: some View {
        switch recommendation {
        case .noAction:
            Text("Nessuna azione richiesta.", bundle: .module)
                .foregroundStyle(.secondary)
        case .collectPayment(let amount, let methods):
            CheckoutCollectPaymentRecommendation(
                amount: amount,
                methods: methods,
                takeCash: takeCash,
                takeElectronic: takeElectronic
            )
        case .attachCustomerForSuspension:
            CheckoutAttachCustomerRecommendation(
                scannerAvailable: scannerAvailable,
                showCardEntry: $showCardEntry,
                scanCard: scanCard
            )
        case .redeemPoints(let maxPoints):
            AsyncButton(String(localized: "Riscatta \(maxPoints) punti", bundle: .module), systemImage: "giftcard") {
                await redeemPoints(maxPoints)
            }
        case .settle:
            AsyncButton(String(localized: "Batti scontrino e chiudi", bundle: .module), systemImage: "checkmark.seal") {
                try await settle()
            }
            .checkoutPrimaryActionStyle()
        case .suspend:
            AsyncButton(String(localized: "Lascia in sospeso", bundle: .module), systemImage: "clock.arrow.circlepath") {
                try await suspend()
            }
        case .verifyTerminalPayment:
            Text("Verifica il pagamento con carta qui sotto prima di incassare altro.", bundle: .module)
        case .reconcile(let actions):
            CheckoutRecoveryActionList(actions: actions)
        case .blocked(let reasons):
            CheckoutBlockedReasonList(reasons: reasons)
        }
    }
}

private struct CheckoutCollectPaymentRecommendation: View {
    let amount: Money
    let methods: [CheckoutPaymentMethod]
    let takeCash: (Money) async -> Void
    let takeElectronic: (Money) async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Incassa ancora \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module)
                .bold()
            ForEach(methods, id: \.rawValue) { method in
                CheckoutRecommendedPaymentButton(
                    method: method,
                    amount: amount,
                    takeCash: takeCash,
                    takeElectronic: takeElectronic
                )
            }
        }
        // Due pulsanti nella stessa riga di una List: senza uno stile proprio il
        // tocco sulla riga li aziona tutti e due.
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

private struct CheckoutRecommendedPaymentButton: View {
    let method: CheckoutPaymentMethod
    let amount: Money
    let takeCash: (Money) async -> Void
    let takeElectronic: (Money) async -> Void

    var body: some View {
        switch method {
        case .contanti:
            AsyncButton(String(localized: "Contanti \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module), systemImage: method.systemImage) {
                await takeCash(amount)
            }
        case .pos:
            AsyncButton(String(localized: "Elettronico \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module), systemImage: method.systemImage) {
                await takeElectronic(amount)
            }
        case .buonoPasto:
            Label(String(localized: "Configura buoni pasto sotto", bundle: .module), systemImage: method.systemImage)
                .foregroundStyle(.secondary)
        case .altro:
            Label(String(localized: "Usa sconti o altri metodi configurati", bundle: .module), systemImage: method.systemImage)
                .foregroundStyle(.secondary)
        }
    }
}

private struct CheckoutAttachCustomerRecommendation: View {
    let scannerAvailable: Bool
    @Binding var showCardEntry: Bool
    let scanCard: () async -> Void

    var body: some View {
        if scannerAvailable {
            AsyncButton(String(localized: "Aggancia cliente", bundle: .module), systemImage: "qrcode.viewfinder") {
                await scanCard()
            }
        } else {
            Button(String(localized: "Aggancia cliente", bundle: .module), systemImage: "qrcode.viewfinder") {
                showCardEntry = true
            }
        }
    }
}

private struct CheckoutRecoveryActionList: View {
    let actions: [CheckoutRecoveryAction]

    var body: some View {
        ForEach(actions, id: \.title) { action in
            Label(action.title, systemImage: "wrench.and.screwdriver")
                .foregroundStyle(EMPalette.accento(.attesa))
        }
    }
}

private struct CheckoutBlockedReasonList: View {
    let reasons: [CheckoutBlocker]

    var body: some View {
        ForEach(reasons.prefix(3), id: \.displayMessage) { reason in
            Label(reason.displayMessage, systemImage: "exclamationmark.triangle")
                .foregroundStyle(EMPalette.accento(.attesa))
        }
    }
}

struct CheckoutFiscalPreviewRequestSection: View {
    let capabilities: CheckoutCapabilities
    @Binding var request: CheckoutFiscalPreviewRequest?

    var body: some View {
        if capabilities.canEmitFiscalDocument || capabilities.canSuspend || capabilities.canSettle {
            Section(String(localized: "Documento fiscale", bundle: .module)) {
                if capabilities.canSettle {
                    Button(String(localized: "Vedi scontrino", bundle: .module), systemImage: "doc.text.magnifyingglass") {
                        request = .settlement
                    }
                }
                if capabilities.canSuspend {
                    Button(String(localized: "Vedi sospeso", bundle: .module), systemImage: "doc.badge.clock") {
                        request = .suspension
                    }
                }
            }
        }
    }
}

struct CheckoutCashDrawerSection: View {
    let openCashDrawer: (() async throws -> Void)?
    @Binding var errorMessage: String?

    var body: some View {
        if let openCashDrawer {
            Section(String(localized: "Cassetto", bundle: .module)) {
                AsyncButton(String(localized: "Apri cassetto", bundle: .module), systemImage: "archivebox") {
                    do {
                        try await openCashDrawer()
                        errorMessage = nil
                    } catch {
                        errorMessage = String(describing: error)
                    }
                }
                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(EMPalette.accento(.attesa))
                }
            }
        }
    }
}
