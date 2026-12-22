internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem

/// Il codice lotteria, il codice fiscale o la partita IVA da stampare.
///
/// Un campo solo: il tipo si riconosce da quello che si digita o si legge, e chi
/// sta alla cassa non deve sceglierlo prima.
struct CheckoutReceiptCustomerSection: View {
    let customer: CheckoutReceiptCustomer?
    let isVisible: Bool
    let actions: CheckoutActions
    @State private var text = ""

    var body: some View {
        if isVisible {
            Section {
                if let customer {
                    LabeledContent(customer.title, value: customer.code)
                    Button(String(localized: "Togli dallo scontrino", bundle: .module), systemImage: "xmark.circle", role: .destructive) {
                        set(nil)
                    }
                } else {
                    TextField(String(localized: "Codice lotteria, codice fiscale o partita IVA", bundle: .module), text: $text)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif
                        .onSubmit(confirm)
                    if let recognized = CheckoutReceiptCustomer(text) {
                        Button(String(localized: "Aggiungi: \(recognized.title)", bundle: .module), systemImage: "checkmark.circle", action: confirm)
                    } else if !text.isEmpty {
                        Text("Codice non riconosciuto: controlla che sia completo.", bundle: .module)
                            .font(.caption)
                            .foregroundStyle(EMPalette.accento(.attesa))
                    }
                }
            } header: {
                Text("Dati sullo scontrino", bundle: .module)
            } footer: {
                Text("Vanno inseriti prima di battere. Il codice lotteria vale solo se il conto è pagato tutto con carta.", bundle: .module)
            }
        }
    }

    private func confirm() {
        guard let recognized = CheckoutReceiptCustomer(text) else { return }
        text = ""
        set(recognized)
    }

    private func set(_ customer: CheckoutReceiptCustomer?) {
        Swift::Task(name: "EMCheckout.CheckoutReceiptCustomerSection.set") {
            try? await actions.run(.setReceiptCustomer(customer))
        }
    }
}

private extension CheckoutReceiptCustomer {
    var title: String {
        switch self {
        case .lottery: String(localized: "Codice lotteria", bundle: .module)
        case .taxCode: String(localized: "Codice fiscale", bundle: .module)
        case .vatNumber: String(localized: "Partita IVA", bundle: .module)
        }
    }
}
