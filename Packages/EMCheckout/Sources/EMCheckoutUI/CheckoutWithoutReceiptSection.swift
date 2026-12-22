internal import SwiftUI
internal import EMCheckout

/// Chiudere un conto pagato quando la RT non stampa.
///
/// Dopo una stampa senza risposta le strade sono due, e la differenza la fa un
/// foglio di carta: se è uscito si registra il suo numero, se non è uscito si
/// chiude da regolarizzare.
struct CheckoutWithoutReceiptSection: View {
    let canClose: Bool
    let outcomeUnknown: Bool
    let actions: CheckoutActions
    let onClosed: () -> Void
    @State private var confirmsClosing = false
    @State private var asksForNumber = false
    @State private var documentNumber = ""

    var body: some View {
        if canClose || outcomeUnknown {
            Section {
                if outcomeUnknown {
                    Button(String(localized: "Lo scontrino è uscito", bundle: .module), systemImage: "receipt") {
                        documentNumber = ""
                        asksForNumber = true
                    }
                }
                if canClose {
                    Button(String(localized: "Chiudi senza scontrino", bundle: .module), systemImage: "printer.dotmatrix") {
                        confirmsClosing = true
                    }
                }
            } header: {
                Text("Se la RT non stampa", bundle: .module)
            } footer: {
                Text("Il tavolo si libera e la vendita resta fra quelle da regolarizzare, in Documenti.", bundle: .module)
            }
            .alert(String(localized: "Numero dello scontrino", bundle: .module), isPresented: $asksForNumber) {
                TextField(String(localized: "Per esempio 0042-0007", bundle: .module), text: $documentNumber)
                Button(String(localized: "Registra", bundle: .module)) { registerPrinted() }
                Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
            } message: {
                Text("Copia il numero del documento stampato in fondo allo scontrino.", bundle: .module)
            }
            .confirmationDialog(
                String(localized: "Chiudere senza scontrino?", bundle: .module),
                isPresented: $confirmsClosing,
                titleVisibility: .visible
            ) {
                Button(String(localized: "Non è uscito niente, chiudi", bundle: .module), role: .destructive) {
                    close()
                }
                Button(String(localized: "Annulla", bundle: .module), role: .cancel) {}
            } message: {
                Text("Controlla che la RT non abbia stampato. L'incasso andrà comunicato con la procedura di emergenza dell'Agenzia delle Entrate.", bundle: .module)
            }
        }
    }

    private func close() {
        Swift::Task(name: "EMCheckout.CheckoutWithoutReceiptSection.close") {
            do {
                try await actions.run(.closeWithoutReceipt(reason: "rt-ferma"))
                onClosed()
            } catch {
                // CheckoutModel maps the failure into lastFailure for the UI.
            }
        }
    }

    private func registerPrinted() {
        let number = documentNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !number.isEmpty else { return }
        Swift::Task(name: "EMCheckout.CheckoutWithoutReceiptSection.registerPrinted") {
            try? await actions.run(.recordPrintedReceipt(documentNumber: number))
        }
    }
}
