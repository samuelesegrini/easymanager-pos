internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem

struct CheckoutReadinessSection: View {
    let scenario: CheckoutScenario
    let settlementIssues: [CheckoutBlocker]
    let suspensionIssues: [CheckoutBlocker]

    var body: some View {
        if !settlementIssues.isEmpty || !suspensionIssues.isEmpty {
            Section(String(localized: "Checklist", bundle: .module)) {
                CheckoutReadinessGroup(title: "Saldo", issues: settlementIssues)
                if scenario.supportsSuspendedBills {
                    CheckoutReadinessGroup(title: "Sospeso", issues: suspensionIssues)
                }
            }
        }
    }
}

private struct CheckoutReadinessGroup: View {
    let title: String
    let issues: [CheckoutBlocker]

    var body: some View {
        DisclosureGroup {
            if issues.isEmpty {
                Label(String(localized: "Pronto", bundle: .module), systemImage: "checkmark.circle")
                    .foregroundStyle(EMPalette.accento(.quiete))
            } else {
                ForEach(issues, id: \.displayMessage) { issue in
                    Label(issue.displayMessage, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.secondary)
                }
            }
        } label: {
            Label(title, systemImage: issues.isEmpty ? "checkmark.circle" : "exclamationmark.circle")
                .foregroundStyle(EMPalette.accento(issues.isEmpty ? .quiete : .attesa))
        }
    }
}
