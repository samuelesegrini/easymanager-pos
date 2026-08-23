import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMCheckout

/// Il reso di un documento: si spuntano le righe che tornano indietro, la RT
/// emette il documento di reso e il registro lo lega all'originale.
///
/// Un reso non cancella niente: lo scontrino di partenza resta emesso e
/// trasmesso, e il reso è un secondo documento che lo rettifica. È il motivo per
/// cui in tutta l'app non esiste un bottone «annulla scontrino».
struct ResoView: View {
    /// Le superfici della cassa: il reso registra dove registra il conto.
    let checkout: CheckoutStores
    let devices: any HardwareAdminData
    let register: any RegisterData
    let documento: FiscalDocument
    let staffId: UUID?

    @State private var righe: [OrderLine] = []
    @State private var quantita: [UUID: Int] = [:]
    @State private var inCorso = false
    @State private var avviso: String?
    @State private var fatto = false
    @Environment(\.dismiss) private var dismiss

    /// Il totale che si sta per rendere.
    private var totale: Money {
        righe.reduce(Money.zero) { somma, riga in
            somma + Money(cents: riga.unitPriceCents * (quantita[riga.id] ?? 0))
        }
    }

    var body: some View {
        Form {
            if righe.isEmpty {
                Section {
                    ContentUnavailableView("Nessuna riga da rendere",
                        systemImage: "arrow.uturn.left",
                        description: Text("Questo documento non è legato a un ordine con righe."))
                }
            } else {
                Section("Righe da rendere") {
                    ForEach(righe) { riga in
                        Stepper(value: Binding(get: { quantita[riga.id] ?? 0 },
                                               set: { quantita[riga.id] = $0 }),
                                in: 0...riga.quantity) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(riga.itemName)
                                    Text("\(EMMoneyFormat.testo(cents: riga.unitPriceCents)) · \(riga.quantity) vendut\(riga.quantity == 1 ? "o" : "i")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(quantita[riga.id] ?? 0)")
                                    .monospacedDigit()
                                    .foregroundStyle((quantita[riga.id] ?? 0) > 0 ? .primary : .secondary)
                            }
                        }
                    }
                }
            }

            Section {
                LabeledContent("Totale reso") {
                    EMMoneyText(cents: totale.cents, stile: .totale)
                }
                Button("Emetti il reso") { Task { await emetti() } }
                    .disabled(totale <= .zero || inCorso)
            } footer: {
                Text("Il documento originale resta emesso: il reso lo rettifica, non lo cancella.")
            }

            if let avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .navigationTitle("Reso \(documento.docNumber ?? "")")
        .task { await carica() }
        .alert("Reso emesso", isPresented: $fatto) {
            Button("OK", role: .cancel) { dismiss() }
        } message: {
            Text("Il documento di reso è stato battuto e registrato.")
        }
    }

    private func carica() async {
        guard let orderId = documento.orderId else {
            avviso = String(localized: "Questo documento non è legato a un ordine: il reso va fatto a mano sulla RT.")
            return
        }
        righe = (try? await register.lines(orderID: orderId)) ?? []
    }

    private func emetti() async {
        inCorso = true; defer { inCorso = false }
        // La riga fiscale può rifiutarsi di nascere: la quantità la digita
        // l'operatore, e una quantità fuori scala non è un caso da ignorare — è
        // una cosa da dire, prima di provare a battere il reso.
        var daRendere: [FiscalReceipt.Line] = []
        do {
            for riga in righe {
                let q = quantita[riga.id] ?? 0
                guard q > 0 else { continue }
                daRendere.append(
                    try FiscalReceipt.Line(description: riga.itemName, quantity: q,
                                           unitPrice: Money(cents: riga.unitPriceCents),
                                           department: fiscalDepartment(forVat: riga.vatRate))
                )
            }
        } catch let issue {
            avviso = issue.displayMessage
            return
        }
        guard !daRendere.isEmpty else { return }

        guard let rows = try? await devices.active() else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        let hub = await HardwareComposer.buildRegistry(from: rows)
        let reso = FiscalRefund(lines: daRendere,
                                originalDocumentNumber: documento.docNumber ?? "",
                                originalDate: documento.docDate)
        // Battere, timbrare, registrare e classificare e' un modulo della
        // cassa: qui si chiama, non si riscrive. La versione scritta a mano
        // mappava lo stato di trasmissione per conto proprio, non timbrava
        // l'ordine, e su un registro muto mostrava il nome di un tipo Swift
        // mentre la RT aveva gia' stampato.
        let emitter = CheckoutFiscalEmitter(
            issuer: HubFiscalIssuer(hub: hub),
            registry: checkout.payments,
            staffID: staffId
        )
        do {
            let esito = try await emitter.refund(
                reso,
                orderID: documento.orderId,
                parentDocumentID: documento.id
            )
            // Il documento e' uscito. Se il registro non l'ha preso, quello che
            // resta da fare e' riconciliare, non riprovare: ribattere
            // stamperebbe un secondo reso.
            if esito.needsReconciliation {
                avviso = String(localized: "Reso battuto, ma il registro non l'ha preso: va riconciliato a mano prima di ribattere.")
            }
            fatto = true
        } catch {
            avviso = error.displayMessage
        }
    }
}
