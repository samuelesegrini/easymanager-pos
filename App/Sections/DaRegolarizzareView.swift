import SwiftUI
import EMCheckout
import EMCoreDomain
import EMDesignSystem

/// Quello che è stato venduto senza uscire dal registratore, e che va ancora
/// comunicato.
struct DaRegolarizzareView: View {
    let checkout: CheckoutStores
    let devices: any HardwareAdminData
    let primaNota: any PrimaNotaData
    let staff: Staff

    @State private var model: DaRegolarizzareModel
    @State private var daSegnare: EMCoreDomain.FiscalDocument?

    init(data: any RegolarizzazioneData, checkout: CheckoutStores, devices: any HardwareAdminData,
         primaNota: any PrimaNotaData, staff: Staff) {
        self.checkout = checkout
        self.devices = devices
        self.primaNota = primaNota
        self.staff = staff
        _model = State(wrappedValue: DaRegolarizzareModel(data: data))
    }

    var body: some View {
        List {
            if let avviso = model.avviso { Section { EMNotice(EMNoticeState(.errore, avviso)) } }
            if !model.totali.isEmpty {
                Section {
                    ForEach(model.totali) { totale in
                        LabeledContent {
                            VStack(alignment: .trailing) {
                                EMMoneyText(cents: totale.lordoCents)
                                Text("Imponibile \(EMMoneyFormat.testo(cents: totale.imponibileCents))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } label: {
                            Text(totale.giornata, format: .dateTime.day().month().year())
                            Text("IVA \(totale.aliquota.formatted())%")
                        }
                    }
                } header: {
                    Text("Totali per la procedura di emergenza")
                } footer: {
                    Text("Con il registratore fermo i corrispettivi del giorno si comunicano dal portale «Fatture e Corrispettivi» dell'Agenzia delle Entrate, con la procedura di emergenza. Per i termini senti il commercialista.")
                }
            }
            if !model.documenti.isEmpty {
                Section {
                    ForEach(model.documenti) { documento in
                        Button { daSegnare = documento } label: {
                            LabeledContent {
                                EMMoneyText(cents: documento.totalCents)
                            } label: {
                                Text(documento.createdAt, format: .dateTime.day().month().hour().minute())
                                if let motivo = documento.transmissionDetail { Text(motivo) }
                            }
                        }
                        // Il colore dei pulsanti renderebbe il motivo illeggibile.
                        .tint(.primary)
                        .disabled(model.inCorso)
                    }
                } header: {
                    Text("Chiuse senza scontrino")
                } footer: {
                    Text("Quando una vendita è stata comunicata, toccala e scrivi il riferimento.")
                }
            }
            if !model.conti.isEmpty {
                Section {
                    ForEach(model.conti) { conto in
                        NavigationLink {
                            CassaView(checkout: checkout, devices: devices,
                                      orderID: conto.orderId, staff: staff,
                                      primaNota: primaNota)
                        } label: {
                            LabeledContent {
                                EMMoneyText(cents: conto.totalCents)
                            } label: {
                                Text(conto.tableName.map { String(localized: "Tavolo \($0)") }
                                     ?? String(localized: "Senza tavolo"))
                                Text(conto.closedAt, format: .dateTime.day().month().hour().minute())
                            }
                        }
                    }
                } header: {
                    Text("Incassati senza documento")
                } footer: {
                    Text("Conti pagati di cui non risulta lo scontrino. Aprili: si può battere adesso, scrivere il numero se la carta era uscita, o segnarli da regolarizzare.")
                }
            }
        }
        .overlay {
            if model.caricato && model.quante == 0 {
                ContentUnavailableView("Tutto in regola", systemImage: "checkmark.seal",
                    description: Text("Ogni vendita ha il suo documento."))
            }
        }
        .navigationTitle("Da regolarizzare")
        .sheet(item: $daSegnare) { documento in
            NavigationStack { SegnaRegolarizzataView(documento: documento, model: model) }
        }
        .refreshable { await model.carica() }
        .task { await model.carica() }
    }
}

private struct SegnaRegolarizzataView: View {
    let documento: EMCoreDomain.FiscalDocument
    let model: DaRegolarizzareModel
    @State private var riferimento = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                LabeledContent("Totale") { EMMoneyText(cents: documento.totalCents, stile: .totale) }
                ForEach(documento.vatBreakdown ?? [], id: \.self) { parte in
                    LabeledContent("IVA \(parte.rate.formatted())%") { EMMoneyText(cents: parte.grossCents) }
                }
            }
            Section {
                TextField("Riferimento", text: $riferimento)
            } footer: {
                Text("Il numero o la data della comunicazione: è quello che si cercherà se qualcuno chiede conto di questa vendita.")
            }
            if let avviso = model.avviso { Section { EMNotice(EMNoticeState(.errore, avviso)) } }
        }
        .navigationTitle("Regolarizzata")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Salva") {
                    Task { if await model.regolarizza(documento, riferimento: riferimento) { dismiss() } }
                }
                .disabled(model.inCorso
                          || riferimento.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
