internal import SwiftUI
internal import EMCheckout
internal import EMDesignSystem
internal import EMMoney

/// Un pagamento con carta di cui non si sa l'esito: verificarlo, o dire com'è
/// finita guardando il POS.
///
/// Sta in cima al conto perché finché c'è non si incassa altro.
struct CheckoutTerminalPaymentSection: View {
    let attempt: CheckoutTerminalAttempt?
    let finding: CheckoutTerminalFinding?
    let actions: CheckoutActions
    @State private var asksForReference = false
    @State private var confirmsNotPaid = false
    @State private var reference = ""

    var body: some View {
        if let attempt {
            Section {
                Label(title(for: attempt), systemImage: "exclamationmark.triangle")
                    .bold()
                    .foregroundStyle(EMPalette.accento(.attesa))
                if let finding {
                    Text(finding.displayMessage)
                }
                AsyncButton(verifyTitle(for: attempt), systemImage: "arrow.clockwise") {
                    try? await actions.run(.verifyTerminalPayment)
                }
                .checkoutPrimaryActionStyle()
                // Con un riferimento la carta è passata di sicuro: resta solo da
                // registrarla, e «non ha pagato» sarebbe una bugia.
                if attempt.reference == nil {
                    Button(String(localized: "Ha pagato", bundle: .module), systemImage: "checkmark.circle") {
                        reference = ""
                        asksForReference = true
                    }
                    Button(String(localized: "Non ha pagato", bundle: .module), systemImage: "xmark.circle") {
                        confirmsNotPaid = true
                    }
                }
            } header: {
                Text("Pagamento con carta da verificare", bundle: .module)
            } footer: {
                Text("Il cliente può aver già pagato. Guarda l'ultimo scontrino del POS prima di ripassare la carta.", bundle: .module)
            }
            .alert(String(localized: "Il cliente ha pagato?", bundle: .module), isPresented: $asksForReference) {
                TextField(String(localized: "Numero operazione (facoltativo)", bundle: .module), text: $reference)
                Button(String(localized: "Registra l'incasso", bundle: .module)) {
                    resolve(.paid(reference: cleanReference))
                }
                Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
            } message: {
                Text("Registra l'incasso solo se lo scontrino del POS dice che l'operazione è stata eseguita.", bundle: .module)
            }
            .confirmationDialog(
                String(localized: "Il POS non ha addebitato niente?", bundle: .module),
                isPresented: $confirmsNotPaid,
                titleVisibility: .visible
            ) {
                Button(String(localized: "Non ha pagato", bundle: .module), role: .destructive) {
                    resolve(.notPaid)
                }
                Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
            } message: {
                Text("Il conto torna da incassare. Se la carta era passata, il cliente pagherà due volte.", bundle: .module)
            }
        }
    }

    private func title(for attempt: CheckoutTerminalAttempt) -> String {
        let amount = EMMoneyFormat.testo(cents: attempt.amount.cents)
        return attempt.reference == nil
            ? String(localized: "Non si sa se i \(amount) sono stati pagati", bundle: .module)
            : String(localized: "\(amount) pagati, ma non ancora registrati", bundle: .module)
    }

    private func verifyTitle(for attempt: CheckoutTerminalAttempt) -> String {
        attempt.reference == nil
            ? String(localized: "Verifica sul POS", bundle: .module)
            : String(localized: "Riprova a registrare", bundle: .module)
    }

    private var cleanReference: String? {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func resolve(_ decision: CheckoutTerminalDecision) {
        Swift::Task(name: "EMCheckout.CheckoutTerminalPaymentSection.resolve") {
            try? await actions.run(.resolveTerminalPayment(decision))
        }
    }
}

private extension CheckoutTerminalFinding {
    var displayMessage: String {
        switch self {
        case .unavailable:
            String(localized: "Il POS non sa dire com'è finita: guarda il suo ultimo scontrino.", bundle: .module)
        case .nothingRecorded:
            String(localized: "Il POS non ricorda nessuna operazione.", bundle: .module)
        case .otherApproved(let summary):
            String(localized: "L'ultima operazione approvata sul POS non è riconducibile a questo conto: \(summary)", bundle: .module)
        case .lastDeclined(let summary):
            String(localized: "L'ultima operazione sul POS non è andata a buon fine: \(summary)", bundle: .module)
        }
    }
}
