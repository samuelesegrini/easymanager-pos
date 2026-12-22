import SwiftUI
import EMCoreDomain
import EMDesignSystem

/// Il pulsante «Preconto», uguale in sala, nelle comande e in cassa.
struct PrecontoButton: View {
    let model: PrecontoModel
    let orderID: UUID
    let tavolo: String

    var body: some View {
        Button("Preconto", systemImage: "printer") {
            Task { await model.stampa(orderID: orderID, tavolo: tavolo) }
        }
        .disabled(model.inCorso)
    }
}

extension View {
    /// Dice com'è andata la stampa del preconto, dovunque la si sia chiesta.
    func esitoPreconto(_ model: PrecontoModel) -> some View {
        alert("Preconto", isPresented: Binding(
            get: { model.esito != nil }, set: { if !$0 { model.esito = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.esito ?? "")
        }
    }
}

/// Nome del locale e messaggio in fondo al preconto.
struct ImpostazioniPrecontoView: View {
    let data: any PrecontoData

    @State private var impostazioni = VenueSettings()
    @State private var caricate = false
    @State private var inCorso = false
    @State private var avviso: EMNoticeState?

    var body: some View {
        Form {
            Section {
                TextField("Nome del locale", text: $impostazioni.name)
                    .onChange(of: impostazioni.name) { _, nuovo in
                        impostazioni.name = String(nuovo.prefix(VenueSettings.maximumNameLength))
                    }
            } header: {
                Text("In testa")
            }
            Section {
                TextField("Grazie e arrivederci", text: $impostazioni.billFooter, axis: .vertical)
                    .lineLimit(2...4)
                    .onChange(of: impostazioni.billFooter) { _, nuovo in
                        impostazioni.billFooter = String(nuovo.prefix(VenueSettings.maximumFooterLength))
                    }
            } header: {
                Text("In fondo")
            } footer: {
                Text("La scritta «non fiscale» c'è sempre e non si toglie: il preconto non sostituisce lo scontrino.")
            }
            if let avviso { Section { EMNotice(avviso) } }
            Section {
                EMButton(inCorso ? "Attendere…" : "Salva") { Task { await salva() } }
                    .disabled(inCorso || !caricate)
            }
        }
        .navigationTitle("Preconto")
        .task { await carica() }
    }

    private func carica() async {
        do {
            impostazioni = try await data.impostazioni()
            // Senza averle lette, salvare le sostituirebbe con dei campi vuoti.
            caricate = true
        } catch {
            avviso = EMNoticeState(.errore, error.displayMessage)
        }
    }

    private func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            try await data.salva(impostazioni)
            avviso = EMNoticeState(.conferma, String(localized: "Salvato."))
        } catch {
            avviso = EMNoticeState(.errore, error.displayMessage)
        }
    }
}

#if DEBUG
#Preview("Preconto — impostazioni") {
    NavigationStack { ImpostazioniPrecontoView(data: PreviewPrecontoData()) }
}
#endif
