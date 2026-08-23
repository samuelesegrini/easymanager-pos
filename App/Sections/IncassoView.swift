import SwiftUI
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// L'incasso di oggi, in grande, per la cassa. Sola lettura; si riaggiorna a mano.
///
/// Somma gli ordini chiusi via l'RPC `revenue_today`; se la lettura fallisce tiene
/// l'ultimo valore invece di azzerarlo.
struct IncassoView: View {
    let orders: any RegisterData
    @State private var cents: Int?
    @State private var caricamento = false

    init(orders: any RegisterData, cents: Int? = nil) {
        self.orders = orders
        _cents = State(initialValue: cents)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Incasso di oggi")
                .font(.headline).foregroundStyle(.secondary)
            if let cents {
                EMMoneyText(cents: cents, stile: .totale)
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Incasso")
        .toolbar { RefreshButton(isLoading: caricamento) { Task { await carica() } } }
        .task { await carica() }
    }

    private func carica() async {
        caricamento = true; defer { caricamento = false }
        if let value = try? await orders.todayRevenueCents() {
            cents = value
        }
    }
}

#if DEBUG
#Preview("Incasso") {
    NavigationStack {
        IncassoView(orders: AppData.preview.register, cents: 123450)
    }
}
#endif
