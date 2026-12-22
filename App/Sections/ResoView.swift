import SwiftUI
import EMCore
import EMCoreDomain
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
    @State private var model: ResoModel
    private let documento: EMCoreDomain.FiscalDocument
    @Environment(\.dismiss) private var dismiss

    /// - Parameter checkout: le superfici della cassa: il reso registra dove
    ///   registra il conto.
    init(
        checkout: CheckoutStores,
        devices: any HardwareAdminData,
        register: any RegisterData,
        documento: EMCoreDomain.FiscalDocument,
        staffId: UUID?
    ) {
        self.documento = documento
        _model = State(
            wrappedValue: ResoModel(
                registry: checkout.payments, devices: devices, register: register,
                documento: documento, staffID: staffId
            )
        )
    }

    var body: some View {
        Form {
            if model.righe.isEmpty {
                Section {
                    ContentUnavailableView("Nessuna riga da rendere",
                        systemImage: "arrow.uturn.left",
                        description: Text("Questo documento non è legato a un ordine con righe."))
                }
            } else {
                Section("Righe da rendere") {
                    ForEach(model.righe) { riga in
                        Stepper(value: Binding(get: { model.quantita[riga.id] ?? 0 },
                                               set: { model.quantita[riga.id] = $0 }),
                                in: 0...riga.quantity) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(riga.itemName)
                                    Text("\(EMMoneyFormat.testo(cents: riga.unitPriceCents)) · \(riga.quantity) vendut\(riga.quantity == 1 ? "o" : "i")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(model.quantita[riga.id] ?? 0)")
                                    .monospacedDigit()
                                    .foregroundStyle((model.quantita[riga.id] ?? 0) > 0 ? .primary : .secondary)
                            }
                        }
                    }
                }
            }

            Section {
                LabeledContent("Totale reso") {
                    EMMoneyText(cents: model.totale.cents, stile: .totale)
                }
                Picker("Soldi resi", selection: $model.metodo) {
                    Text("In contanti").tag(CheckoutPaymentMethod.contanti)
                    Text("Sulla carta").tag(CheckoutPaymentMethod.pos)
                }
                Button("Emetti il reso") { Task { await model.emetti() } }
                    .disabled(!model.puoEmettere || model.inCorso)
            } footer: {
                Text("Il documento originale resta emesso: il reso lo rettifica, non lo cancella. Per rendere sulla carta fai lo storno dal POS: qui si registra soltanto.")
            }

            if let avviso = model.avviso {
                Section { EMNotice(EMNoticeState(.errore, avviso)) }
            }
        }
        .navigationTitle("Reso \(documento.docNumber ?? "")")
        .task { await model.carica() }
        .alert("Reso emesso", isPresented: $model.fatto) {
            Button("OK", role: .cancel) { dismiss() }
        } message: {
            Text("Il documento di reso è stato battuto e registrato.")
        }
    }
}
