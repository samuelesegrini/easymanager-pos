import SwiftUI
import EMCore
import EMDesignSystem
import EMHardwareKit
import EMCheckout

/// Il reso di un documento: si spuntano le righe che tornano indietro, la RT
/// emette il documento di reso e il registro lo lega all'originale.
///
/// Un reso non cancella niente: lo scontrino di partenza resta emesso e
/// trasmesso, e il reso è un secondo documento che lo rettifica. È il motivo per
/// cui in tutta l'app non esiste un bottone «annulla scontrino».
struct ResoView: View {
    let client: SupabaseClient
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
                                    Text("\(EMMoney.testo(cents: riga.unitPriceCents)) · \(riga.quantity) vendut\(riga.quantity == 1 ? "o" : "i")")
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
        righe = (try? await OrderRepository(client: client).lines(orderId: orderId)) ?? []
    }

    private func emetti() async {
        inCorso = true; defer { inCorso = false }
        let daRendere = righe.compactMap { riga -> FiscalReceipt.Line? in
            let q = quantita[riga.id] ?? 0
            guard q > 0 else { return nil }
            return FiscalReceipt.Line(description: riga.itemName, quantity: q,
                                      unitPrice: Money(cents: riga.unitPriceCents),
                                      department: fiscalDepartment(forVat: riga.vatRate))
        }
        guard !daRendere.isEmpty else { return }

        guard let rows = try? await DeviceRepository(client: client).devices(),
              let rt = try? await HardwareComposer.buildRegistry(from: rows).fiscalRegister()
        else {
            avviso = String(localized: "Nessun registratore fiscale configurato in Hardware.")
            return
        }
        let reso = FiscalRefund(lines: daRendere,
                                originalDocumentNumber: documento.docNumber ?? "",
                                originalDate: documento.docDate)
        do {
            // Prima si batte, poi si registra: se l'ordine fosse inverso il
            // registro conterrebbe resi mai usciti dalla stampante.
            let esito = try await rt.refund(reso)
            _ = try await CheckoutRepository(client: client).recordFiscalDocument(
                kind: .reso, orderId: documento.orderId, parentDocumentId: documento.id,
                docNumber: esito.documentNumber, totalCents: reso.total.cents,
                transmissionStatus: TransmissionStatus(rawValue: esito.transmission.rawValue) ?? .sconosciuto,
                transmissionDetail: esito.transmissionDetail, rawResponse: esito.rawResponse,
                staffId: staffId)
            fatto = true
        } catch let e as HardwareError {
            avviso = e.displayMessage
        } catch {
            avviso = String(describing: error)
        }
    }
}
