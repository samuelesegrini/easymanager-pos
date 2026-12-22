internal import Foundation
internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem
internal import EMMoney

struct CheckoutPaymentSection: View {
    let state: CheckoutState
    let actions: CheckoutActions
    let paymentPolicy: CheckoutPaymentPolicy
    @Binding var splitWays: Int
    @Binding var valoreBuono: String
    @Binding var numeroBuoni: Int
    @State private var manualAmount = ""
    @State private var manualReference = ""
    @State private var manualMethod: CheckoutPaymentMethod = .contanti

    var body: some View {
        let capabilities = state.capabilities
        if capabilities.canRecordPayment {
            Section(String(localized: "Incassa", bundle: .module)) {
                CheckoutTerminalPicker(
                    choices: state.terminalChoices, selectedID: state.selectedTerminalID, actions: actions
                )
                CheckoutFullPaymentButtons(outstanding: state.outstanding, capabilities: capabilities, actions: actions)
                CheckoutManualPaymentControls(
                    outstanding: state.outstanding,
                    paymentPolicy: paymentPolicy,
                    actions: actions,
                    capabilities: capabilities,
                    amountText: $manualAmount,
                    referenceText: $manualReference,
                    selectedMethod: $manualMethod
                )
                CheckoutTenderSuggestionControls(suggestions: state.cashTenderSuggestions, actions: actions)
                SplitControls(bill: state.bill, outstanding: state.outstanding, capabilities: capabilities, ways: $splitWays) { quota, method in
                    if method == .contanti {
                        try? await actions.run(.takeCash(quota))
                    } else {
                        try? await actions.run(.takeElectronic(quota, manualReference: nil))
                    }
                }
                if capabilities.canTakeVoucher {
                    CheckoutVoucherControls(
                        outstanding: state.outstanding,
                        paymentPolicy: paymentPolicy,
                        actions: actions,
                        valoreBuono: $valoreBuono,
                        numeroBuoni: $numeroBuoni,
                        maximumVoucherCount: state.maximumVoucherCount
                    )
                }
            }
        }
    }
}

/// Con quale terminale incassare. Compare solo quando ce n'è più d'uno.
private struct CheckoutTerminalPicker: View {
    let choices: [CheckoutTerminalChoice]
    let selectedID: String?
    let actions: CheckoutActions

    var body: some View {
        if choices.count > 1 {
            Picker(String(localized: "Elettronico con", bundle: .module), selection: Binding(
                get: { selectedID ?? "" },
                set: { id in Task { try? await actions.run(.selectTerminal(id: id)) } }
            )) {
                ForEach(choices) { Text($0.name).tag($0.id) }
            }
        }
    }
}

private struct CheckoutManualPaymentControls: View {
    let outstanding: Money
    let paymentPolicy: CheckoutPaymentPolicy
    let actions: CheckoutActions
    let capabilities: CheckoutCapabilities
    @Binding var amountText: String
    @Binding var referenceText: String
    @Binding var selectedMethod: CheckoutPaymentMethod

    private var methods: [CheckoutPaymentMethod] {
        capabilities.availablePaymentMethods
    }

    var body: some View {
        DisclosureGroup(String(localized: "Importo manuale", bundle: .module)) {
            Picker(String(localized: "Metodo", bundle: .module), selection: $selectedMethod) {
                ForEach(methods, id: \.rawValue) { method in
                    Label(method.displayTitle, systemImage: method.systemImage)
                        .tag(method)
                }
            }
            TextField(String(localized: "Importo", bundle: .module), text: $amountText)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            if selectedMethod == .pos && capabilities.canEnterManualElectronicReference {
                TextField(String(localized: "Riferimento POS", bundle: .module), text: $referenceText)
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    #endif
            }
            if let amount = Money(euroText: amountText) {
                CheckoutManualPaymentSubmitButton(
                    outstanding: outstanding,
                    paymentPolicy: paymentPolicy,
                    actions: actions,
                    amount: amount,
                    method: selectedMethod,
                    reference: referenceText,
                    reset: reset
                )
            }
        }
    }

    private func reset() {
        amountText = ""
        referenceText = ""
    }
}

private struct CheckoutManualPaymentSubmitButton: View {
    let outstanding: Money
    let paymentPolicy: CheckoutPaymentPolicy
    let actions: CheckoutActions
    let amount: Money
    let method: CheckoutPaymentMethod
    let reference: String
    let reset: () -> Void

    var body: some View {
        let quote = try? quotePayment(
            method: method,
            tendered: amount,
            outstanding: outstanding,
            policy: paymentPolicy
        )
        AsyncButton(String(localized: "Registra \(EMMoneyFormat.testo(cents: amount.cents))", bundle: .module), systemImage: method.systemImage) {
            switch method {
            case .contanti:
                try? await actions.run(.takeCash(amount))
            case .pos:
                try? await actions.run(.takeElectronic(amount, manualReference: cleanReference))
            case .buonoPasto:
                try? await actions.run(.takeVoucher(value: amount, count: 1))
            case .altro:
                try? await actions.run(.redeem(points: 0))
            }
            reset()
        }
        .disabled(quote == nil || quote?.amountToRecord ?? .zero <= .zero)
        if let quote, quote.changeDue > .zero {
            Text("Resto: \(EMMoneyFormat.testo(cents: quote.changeDue.cents))", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var cleanReference: String? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct CheckoutTenderSuggestionControls: View {
    let suggestions: [CheckoutTenderSuggestion]
    let actions: CheckoutActions

    var body: some View {
        let cashSuggestions = suggestions.filter { !$0.isExact }
        if !cashSuggestions.isEmpty {
            DisclosureGroup(String(localized: "Importi rapidi", bundle: .module)) {
                CheckoutTenderSuggestionGroup(title: "Contanti", suggestions: cashSuggestions) { suggestion in
                    try? await actions.run(.takeRemainingCash(tendered: suggestion.tendered))
                }
            }
        }
    }
}

private struct CheckoutTenderSuggestionGroup: View {
    let title: String
    let suggestions: [CheckoutTenderSuggestion]
    let submit: (CheckoutTenderSuggestion) async -> Void

    var body: some View {
        if !suggestions.isEmpty {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(suggestions) { suggestion in
                AsyncButton(suggestion.title) {
                    await submit(suggestion)
                }
                if suggestion.changeDue > .zero {
                    Text("Resto: \(EMMoneyFormat.testo(cents: suggestion.changeDue.cents))", bundle: .module)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct CheckoutFullPaymentButtons: View {
    let outstanding: Money
    let capabilities: CheckoutCapabilities
    let actions: CheckoutActions

    var body: some View {
        if capabilities.canTakeCash {
            AsyncButton(String(localized: "Contanti — tutto (\(EMMoneyFormat.testo(cents: outstanding.cents)))", bundle: .module)) {
                try? await actions.run(.takeRemainingCash(tendered: nil))
            }
        }
        if capabilities.canTakeElectronic {
            AsyncButton(String(localized: "Elettronico — tutto (\(EMMoneyFormat.testo(cents: outstanding.cents)))", bundle: .module)) {
                try? await actions.run(.takeRemainingElectronic(manualReference: nil))
            }
        }
    }
}

struct CheckoutVoidLastPaymentSection: View {
    let hasPayments: Bool
    let canVoid: Bool
    let voidLastPayment: () async -> Void

    var body: some View {
        if hasPayments {
            Section {
                AsyncButton(String(localized: "Annulla ultimo pagamento", bundle: .module), systemImage: "arrow.uturn.backward", role: .destructive) {
                    await voidLastPayment()
                }
                .disabled(!canVoid)
            } footer: {
                if !canVoid {
                    Text("L'annullo è disponibile solo prima dell'emissione fiscale e se lo store lo supporta.", bundle: .module)
                }
            }
        }
    }
}

private extension CheckoutTenderSuggestion {
    var title: String {
        if isExact {
            return String(localized: "Incassa \(EMMoneyFormat.testo(cents: tendered.cents))", bundle: .module)
        }
        return String(localized: "Ricevi \(EMMoneyFormat.testo(cents: tendered.cents))", bundle: .module)
    }
}

private struct CheckoutVoucherControls: View {
    let outstanding: Money
    let paymentPolicy: CheckoutPaymentPolicy
    let actions: CheckoutActions
    @Binding var valoreBuono: String
    @Binding var numeroBuoni: Int
    let maximumVoucherCount: Int

    var body: some View {
        DisclosureGroup(String(localized: "Buoni pasto", bundle: .module)) {
            TextField(String(localized: "Valore del buono", bundle: .module),
                      text: $valoreBuono)
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            Stepper(String(localized: "\(numeroBuoni) buoni", bundle: .module), value: $numeroBuoni, in: 1...maximumVoucherCount)
            if let valore = Money(euroText: valoreBuono) {
                CheckoutVoucherSubmitButton(
                    outstanding: outstanding,
                    paymentPolicy: paymentPolicy,
                    actions: actions,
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
    let outstanding: Money
    let paymentPolicy: CheckoutPaymentPolicy
    let actions: CheckoutActions
    let value: Money
    let count: Int
    let reset: () -> Void

    var body: some View {
        let tendered = Money(cents: value.cents * count)
        let quote = try? quotePayment(
            method: .buonoPasto,
            tendered: tendered,
            outstanding: outstanding,
            policy: paymentPolicy
        )
        let quota = quote?.amountToRecord ?? .zero
        AsyncButton(String(localized: "Incassa \(EMMoneyFormat.testo(cents: quota.cents))", bundle: .module)) {
            try? await actions.run(.takeVoucher(value: value, count: count))
            reset()
        }
        .disabled(quote == nil || quota <= .zero)
        if tendered > outstanding && quote != nil {
            Text("Il valore in più non si restituisce.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
