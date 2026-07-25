import SwiftUI
import EMCore
import EMHardwareKit

/// L'incasso di oggi, in grande, per la cassa. Sola lettura; si riaggiorna a mano.
///
/// Somma gli ordini chiusi via l'RPC `revenue_today`; se la lettura fallisce tiene
/// l'ultimo valore invece di azzerarlo.
struct IncassoView: View {
    let client: SupabaseClient
    @State private var cents: Int?
    @State private var loading = false

    init(client: SupabaseClient, cents: Int? = nil) {
        self.client = client
        _cents = State(initialValue: cents)
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Incasso di oggi")
                .font(.headline).foregroundStyle(.secondary)
            if let cents {
                Text("€ \(Money(cents: cents).formatted())")
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Incasso")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Aggiorna", systemImage: "arrow.clockwise") {
                    Task { await load() }
                }
                .disabled(loading)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true; defer { loading = false }
        if let value = try? await OrderRepository(client: client).todayRevenueCents() {
            cents = value
        }
    }
}

#if DEBUG
#Preview("Incasso") {
    NavigationStack {
        IncassoView(client: AppModel.preview(.needsSetup).client, cents: 123450)
    }
}
#endif
