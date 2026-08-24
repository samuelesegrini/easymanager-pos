internal import SwiftUI
internal import EMCheckout

struct CheckoutSettlementSection: View {
    let capabilities: CheckoutCapabilities
    let isSuspended: Bool
    let settle: () async throws -> Void

    var body: some View {
        if capabilities.canSettle {
            if isSuspended {
                CheckoutSuspendedSettlementSection(settle: settle)
            } else {
                CheckoutStandardSettlementSection(settle: settle)
            }
        }
    }
}

private struct CheckoutSuspendedSettlementSection: View {
    let settle: () async throws -> Void

    var body: some View {
        Section {
            AsyncButton(String(localized: "Batti il documento di saldo", bundle: .module)) {
                try await settle()
            }
            .checkoutPrimaryActionStyle()
        } footer: {
            Text("Richiama lo scontrino battuto come non riscosso: è il secondo documento che la legge chiede al momento dell'incasso.", bundle: .module)
        }
    }
}

private struct CheckoutStandardSettlementSection: View {
    let settle: () async throws -> Void

    var body: some View {
        Section {
            AsyncButton(String(localized: "Batti scontrino e chiudi", bundle: .module)) {
                try await settle()
            }
            .checkoutPrimaryActionStyle()
        }
    }
}
