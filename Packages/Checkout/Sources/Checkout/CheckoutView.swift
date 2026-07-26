import SwiftUI
import EMCore
import EMHardwareKit

/// Il conto alla cassa: righe, quanto resta, e i modi per incassare. Il "resta" si
/// aggiorna a ogni pagamento; a saldo zero si batte lo scontrino e il tavolo si libera.
public struct CheckoutView: View {
    @State private var model: CheckoutModel
    @State private var splitWays = 2
    @State private var showSettled = false

    public init(client: SupabaseClient, orderId: UUID, staffId: UUID?,
                fiscal: any FiscalRegister, terminal: (any PaymentTerminal)?) {
        _model = State(initialValue: CheckoutModel(client: client, orderId: orderId,
            staffId: staffId, fiscal: fiscal, terminal: terminal))
    }

    public var body: some View {
        List {
            Section("Conto") {
                ForEach(model.bill.lines) { item in
                    HStack {
                        Text("\(item.quantity)× \(item.name)")
                        Spacer()
                        Text("€ \(item.total.formatted())").monospacedDigit()
                    }
                }
            }
            Section {
                HStack {
                    Text("Resta").font(.headline)
                    Spacer()
                    Text("€ \(model.outstanding.formatted())")
                        .font(.title2.bold()).monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            if model.outstanding > .zero {
                Section("Incassa") {
                    Button("Contanti — tutto (€ \(model.outstanding.formatted()))") {
                        Task { await model.takeCash(model.outstanding) }
                    }
                    Button("Elettronico — tutto (€ \(model.outstanding.formatted()))") {
                        Task { await model.takeElectronic(model.outstanding) }
                    }
                    SplitControls(outstanding: model.outstanding, ways: $splitWays) { quota, method in
                        Task {
                            if method == .contanti { await model.takeCash(quota) }
                            else { await model.takeElectronic(quota) }
                        }
                    }
                }
            } else {
                Section {
                    Button("Batti scontrino e chiudi") {
                        Task {
                            do { try await model.settle(); showSettled = true }
                            catch { /* model.lastError mostrato sotto */ }
                        }
                    }.buttonStyle(.borderedProminent)
                }
            }
            if let err = model.lastError {
                Section { Text(err).font(.footnote).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Cassa")
        .task { await model.load() }
        .alert("Conto chiuso", isPresented: $showSettled) {
            Button("OK", role: .cancel) {}
        } message: { Text("Scontrino battuto, tavolo liberato.") }
    }
}
